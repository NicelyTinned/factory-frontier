//! Networking for scripts: HTTP(S) requests, TCP client sockets and UDP
//! sockets. Nothing here ever blocks the frame loop: every operation runs on a
//! worker thread and reports back through a channel that [`Net::poll`] drains
//! once per frame on the main thread.
//!
//! HTTP results are handed back to the engine to be delivered to Luau
//! callbacks; socket data is queued per socket until the script reads it.

use std::{
    collections::{HashMap, VecDeque},
    io::{Read, Write},
    net::{Shutdown, TcpStream, ToSocketAddrs, UdpSocket},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, Sender},
    },
    thread,
    time::Duration,
};

pub const MAX_HTTP_IN_FLIGHT: usize = 16;
pub const MAX_SOCKETS: usize = 32;
pub const MAX_REQUEST_BODY: usize = 8 * 1024 * 1024;
pub const MAX_RESPONSE_BODY: usize = 16 * 1024 * 1024;
/// Unread bytes a socket may buffer before it is closed with an error.
pub const MAX_INBOX: usize = 8 * 1024 * 1024;
pub const MAX_DATAGRAM: usize = 65_507;
const MAX_UDP_QUEUE: usize = 1024;

const METHODS: [&str; 6] = ["GET", "POST", "PUT", "DELETE", "PATCH", "HEAD"];

pub struct HttpRequest {
    pub url: String,
    pub method: String,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
    pub timeout: Duration,
}

#[derive(Debug, Default, Clone)]
pub struct HttpResult {
    /// True for any 2xx response.
    pub ok: bool,
    /// 0 when no response was received (see `error`).
    pub status: u16,
    pub body: Vec<u8>,
    /// Header names are lower-cased.
    pub headers: Vec<(String, String)>,
    pub error: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SockState {
    Connecting,
    Open,
    Closed,
}

impl SockState {
    pub fn as_str(self) -> &'static str {
        match self {
            SockState::Connecting => "connecting",
            SockState::Open => "open",
            SockState::Closed => "closed",
        }
    }
}

enum Event {
    Http { id: u32, res: HttpResult },
    TcpOpen { id: u32 },
    TcpData { id: u32, data: Vec<u8> },
    TcpClosed { id: u32, error: Option<String> },
    UdpData { id: u32, data: Vec<u8>, host: String, port: u16 },
}

struct TcpSock {
    state: SockState,
    error: Option<String>,
    inbox: Vec<u8>,
    /// Dropping the sender ends the writer thread, which shuts the socket down.
    out: Option<Sender<Vec<u8>>>,
}

struct UdpSock {
    socket: UdpSocket,
    closed: Arc<AtomicBool>,
    inbox: VecDeque<(Vec<u8>, String, u16)>,
}

enum Sock {
    Tcp(TcpSock),
    Udp(UdpSock),
}

pub struct Net {
    enabled: bool,
    tx: Sender<Event>,
    rx: Receiver<Event>,
    next_id: u32,
    http_in_flight: usize,
    sockets: HashMap<u32, Sock>,
}

fn http_error(msg: impl Into<String>) -> HttpResult {
    HttpResult { error: Some(msg.into()), ..Default::default() }
}

/// Runs one request to completion. Blocking: call from a worker thread.
pub fn perform_http(req: &HttpRequest) -> HttpResult {
    let agent = ureq::AgentBuilder::new()
        .timeout(req.timeout)
        .redirects(5)
        .user_agent(concat!("tiny-engine/", env!("CARGO_PKG_VERSION")))
        .build();
    let mut request = agent.request(&req.method, &req.url);
    for (k, v) in &req.headers {
        request = request.set(k, v);
    }
    let sent = if req.body.is_empty() { request.call() } else { request.send_bytes(&req.body) };
    let response = match sent {
        Ok(r) => r,
        // 4xx / 5xx still carry a response the game may want to read.
        Err(ureq::Error::Status(_, r)) => r,
        Err(e) => return http_error(e.to_string()),
    };
    let status = response.status();
    let headers: Vec<(String, String)> = response
        .headers_names()
        .into_iter()
        .filter_map(|n| response.header(&n).map(|v| (n.to_ascii_lowercase(), v.to_string())))
        .collect();
    let mut body = Vec::new();
    if let Err(e) = response.into_reader().take(MAX_RESPONSE_BODY as u64 + 1).read_to_end(&mut body) {
        return http_error(format!("reading response: {e}"));
    }
    if body.len() > MAX_RESPONSE_BODY {
        return http_error(format!("response larger than {MAX_RESPONSE_BODY} bytes"));
    }
    HttpResult { ok: (200..300).contains(&status), status, body, headers, error: None }
}

impl Net {
    pub fn new(enabled: bool) -> Self {
        let (tx, rx) = mpsc::channel();
        Self { enabled, tx, rx, next_id: 1, http_in_flight: 0, sockets: HashMap::new() }
    }

    pub fn enabled(&self) -> bool {
        self.enabled
    }

    fn check_enabled(&self) -> Result<(), String> {
        if self.enabled {
            Ok(())
        } else {
            Err("network access is disabled: set `network = true` under [permissions] in project.toml".into())
        }
    }

    fn alloc_id(&mut self) -> u32 {
        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(1).max(1);
        id
    }

    // ---- HTTP -----------------------------------------------------------

    /// Starts a request; its result is delivered by a later [`Net::poll`].
    pub fn http(&mut self, mut req: HttpRequest) -> Result<u32, String> {
        self.check_enabled()?;
        req.method = req.method.to_ascii_uppercase();
        if !METHODS.contains(&req.method.as_str()) {
            return Err(format!("unsupported HTTP method '{}' (use {})", req.method, METHODS.join(", ")));
        }
        if !(req.url.starts_with("http://") || req.url.starts_with("https://")) {
            return Err(format!("url '{}' must start with http:// or https://", req.url));
        }
        if req.body.len() > MAX_REQUEST_BODY {
            return Err(format!("request body is {} bytes (limit {MAX_REQUEST_BODY})", req.body.len()));
        }
        if self.http_in_flight >= MAX_HTTP_IN_FLIGHT {
            return Err(format!("too many requests in flight (limit {MAX_HTTP_IN_FLIGHT})"));
        }
        let id = self.alloc_id();
        let tx = self.tx.clone();
        thread::Builder::new()
            .name("tiny-http".into())
            .spawn(move || {
                let res = perform_http(&req);
                let _ = tx.send(Event::Http { id, res });
            })
            .map_err(|e| format!("cannot start request thread: {e}"))?;
        self.http_in_flight += 1;
        Ok(id)
    }

    // ---- TCP ------------------------------------------------------------

    pub fn tcp_connect(&mut self, host: &str, port: u16) -> Result<u32, String> {
        self.check_enabled()?;
        self.check_socket_limit()?;
        let id = self.alloc_id();
        let (out_tx, out_rx) = mpsc::channel::<Vec<u8>>();
        let tx = self.tx.clone();
        let host = host.to_string();
        thread::Builder::new()
            .name("tiny-tcp".into())
            .spawn(move || tcp_worker(id, host, port, out_rx, tx))
            .map_err(|e| format!("cannot start socket thread: {e}"))?;
        self.sockets.insert(id, Sock::Tcp(TcpSock { state: SockState::Connecting, error: None, inbox: Vec::new(), out: Some(out_tx) }));
        Ok(id)
    }

    pub fn tcp_send(&mut self, id: u32, data: &[u8]) -> Result<(), String> {
        match self.sockets.get_mut(&id) {
            Some(Sock::Tcp(t)) => match (&t.state, &t.out) {
                (SockState::Closed, _) | (_, None) => Err("socket is closed".into()),
                (_, Some(out)) => out.send(data.to_vec()).map_err(|_| "socket is closed".to_string()),
            },
            _ => Err(format!("{id} is not an open TCP socket")),
        }
    }

    /// All bytes received since the last call, or `None` when nothing new.
    pub fn tcp_recv(&mut self, id: u32) -> Option<Vec<u8>> {
        match self.sockets.get_mut(&id) {
            Some(Sock::Tcp(t)) if !t.inbox.is_empty() => Some(std::mem::take(&mut t.inbox)),
            _ => None,
        }
    }

    pub fn tcp_state(&self, id: u32) -> Option<(SockState, Option<&str>)> {
        match self.sockets.get(&id) {
            Some(Sock::Tcp(t)) => Some((t.state, t.error.as_deref())),
            _ => None,
        }
    }

    // ---- UDP ------------------------------------------------------------

    /// Binds a UDP socket. `port` 0 picks a free one. Returns `(id, local port)`.
    pub fn udp_bind(&mut self, port: u16) -> Result<(u32, u16), String> {
        self.check_enabled()?;
        self.check_socket_limit()?;
        let socket = UdpSocket::bind(("0.0.0.0", port)).map_err(|e| format!("udp bind {port}: {e}"))?;
        let local = socket.local_addr().map_err(|e| e.to_string())?.port();
        socket.set_read_timeout(Some(Duration::from_millis(200))).map_err(|e| e.to_string())?;
        let reader = socket.try_clone().map_err(|e| e.to_string())?;
        let id = self.alloc_id();
        let closed = Arc::new(AtomicBool::new(false));
        let (tx, flag) = (self.tx.clone(), closed.clone());
        thread::Builder::new()
            .name("tiny-udp".into())
            .spawn(move || {
                let mut buf = vec![0u8; MAX_DATAGRAM];
                while !flag.load(Ordering::Relaxed) {
                    match reader.recv_from(&mut buf) {
                        Ok((n, from)) => {
                            let ev = Event::UdpData { id, data: buf[..n].to_vec(), host: from.ip().to_string(), port: from.port() };
                            if tx.send(ev).is_err() {
                                break;
                            }
                        }
                        // Read timeouts just let us re-check the closed flag.
                        Err(_) => {}
                    }
                }
            })
            .map_err(|e| format!("cannot start socket thread: {e}"))?;
        self.sockets.insert(id, Sock::Udp(UdpSock { socket, closed, inbox: VecDeque::new() }));
        Ok((id, local))
    }

    pub fn udp_send(&mut self, id: u32, host: &str, port: u16, data: &[u8]) -> Result<(), String> {
        if data.len() > MAX_DATAGRAM {
            return Err(format!("datagram is {} bytes (limit {MAX_DATAGRAM})", data.len()));
        }
        match self.sockets.get(&id) {
            Some(Sock::Udp(u)) => {
                let addr = (host, port)
                    .to_socket_addrs()
                    .map_err(|e| format!("cannot resolve '{host}': {e}"))?
                    .next()
                    .ok_or_else(|| format!("cannot resolve '{host}'"))?;
                u.socket.send_to(data, addr).map(|_| ()).map_err(|e| format!("udp send: {e}"))
            }
            _ => Err(format!("{id} is not a UDP socket")),
        }
    }

    /// The oldest queued datagram: `(data, sender host, sender port)`.
    pub fn udp_recv(&mut self, id: u32) -> Option<(Vec<u8>, String, u16)> {
        match self.sockets.get_mut(&id) {
            Some(Sock::Udp(u)) => u.inbox.pop_front(),
            _ => None,
        }
    }

    // ---- shared ---------------------------------------------------------

    fn check_socket_limit(&self) -> Result<(), String> {
        if self.sockets.len() >= MAX_SOCKETS {
            Err(format!("too many open sockets (limit {MAX_SOCKETS}); close some with net.close"))
        } else {
            Ok(())
        }
    }

    /// Closes every socket (used when the game reloads).
    pub fn close_all(&mut self) {
        let ids: Vec<u32> = self.sockets.keys().copied().collect();
        for id in ids {
            self.close(id);
        }
    }

    /// Closes and forgets a socket (any kind). Unknown ids are ignored.
    pub fn close(&mut self, id: u32) {
        if let Some(Sock::Udp(u)) = self.sockets.remove(&id) {
            u.closed.store(true, Ordering::Relaxed);
        }
        // Dropping a TcpSock drops its sender, which ends the worker threads.
    }

    /// Drains worker events into socket queues; returns finished HTTP requests.
    pub fn poll(&mut self) -> Vec<(u32, HttpResult)> {
        let mut done = Vec::new();
        while let Ok(ev) = self.rx.try_recv() {
            match ev {
                Event::Http { id, res } => {
                    self.http_in_flight = self.http_in_flight.saturating_sub(1);
                    done.push((id, res));
                }
                Event::TcpOpen { id } => {
                    if let Some(Sock::Tcp(t)) = self.sockets.get_mut(&id) {
                        if t.state == SockState::Connecting {
                            t.state = SockState::Open;
                        }
                    }
                }
                Event::TcpData { id, data } => {
                    if let Some(Sock::Tcp(t)) = self.sockets.get_mut(&id) {
                        if t.inbox.len() + data.len() > MAX_INBOX {
                            t.state = SockState::Closed;
                            t.error = Some("receive buffer overflow: call net.tcp_recv more often".into());
                            t.out = None;
                        } else if t.state != SockState::Closed {
                            t.inbox.extend_from_slice(&data);
                        }
                    }
                }
                Event::TcpClosed { id, error } => {
                    if let Some(Sock::Tcp(t)) = self.sockets.get_mut(&id) {
                        t.state = SockState::Closed;
                        if t.error.is_none() {
                            t.error = error;
                        }
                        t.out = None;
                    }
                }
                Event::UdpData { id, data, host, port } => {
                    if let Some(Sock::Udp(u)) = self.sockets.get_mut(&id) {
                        if u.inbox.len() < MAX_UDP_QUEUE {
                            u.inbox.push_back((data, host, port));
                        } // else: drop, like a full OS buffer would
                    }
                }
            }
        }
        done
    }
}

impl Drop for Net {
    fn drop(&mut self) {
        self.close_all();
    }
}

fn tcp_worker(id: u32, host: String, port: u16, out_rx: Receiver<Vec<u8>>, tx: Sender<Event>) {
    let fail = |msg: String| {
        let _ = tx.send(Event::TcpClosed { id, error: Some(msg) });
    };
    let addr = match (host.as_str(), port).to_socket_addrs() {
        Ok(mut it) => it.next(),
        Err(e) => return fail(format!("cannot resolve '{host}': {e}")),
    };
    let Some(addr) = addr else { return fail(format!("cannot resolve '{host}'")) };
    let stream = match TcpStream::connect_timeout(&addr, Duration::from_secs(10)) {
        Ok(s) => s,
        Err(e) => return fail(format!("connect to {host}:{port}: {e}")),
    };
    let _ = stream.set_nodelay(true);
    let mut writer = match stream.try_clone() {
        Ok(w) => w,
        Err(e) => return fail(e.to_string()),
    };
    let _ = tx.send(Event::TcpOpen { id });

    let rtx = tx.clone();
    let mut reader = stream;
    let spawned = thread::Builder::new().name("tiny-tcp-read".into()).spawn(move || {
        let mut buf = vec![0u8; 16 * 1024];
        loop {
            match reader.read(&mut buf) {
                Ok(0) => {
                    let _ = rtx.send(Event::TcpClosed { id, error: None });
                    break;
                }
                Ok(n) => {
                    if rtx.send(Event::TcpData { id, data: buf[..n].to_vec() }).is_err() {
                        break;
                    }
                }
                Err(e) => {
                    let _ = rtx.send(Event::TcpClosed { id, error: Some(e.to_string()) });
                    break;
                }
            }
        }
    });
    if let Err(e) = spawned {
        return fail(format!("cannot start reader thread: {e}"));
    }

    // This thread becomes the writer until the script closes the socket.
    while let Ok(chunk) = out_rx.recv() {
        if let Err(e) = writer.write_all(&chunk) {
            let _ = tx.send(Event::TcpClosed { id, error: Some(format!("send: {e}")) });
            break;
        }
    }
    let _ = writer.shutdown(Shutdown::Both);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{net::TcpListener, time::Instant};

    /// Polls until `f` returns a value. `f` also receives the HTTP results
    /// that this poll finished.
    fn wait<T>(net: &mut Net, mut f: impl FnMut(&mut Net, Vec<(u32, HttpResult)>) -> Option<T>) -> T {
        let start = Instant::now();
        loop {
            let done = net.poll();
            if let Some(v) = f(net, done) {
                return v;
            }
            assert!(start.elapsed() < Duration::from_secs(10), "timed out waiting for network event");
            thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn disabled_network_is_refused() {
        let mut n = Net::new(false);
        let e = n.tcp_connect("127.0.0.1", 1).unwrap_err();
        assert!(e.contains("project.toml"), "{e}");
        assert!(n.udp_bind(0).is_err());
        let req = HttpRequest { url: "http://x".into(), method: "GET".into(), headers: vec![], body: vec![], timeout: Duration::from_secs(1) };
        assert!(n.http(req).is_err());
    }

    #[test]
    fn http_validation() {
        let mut n = Net::new(true);
        let mk = |url: &str, method: &str| HttpRequest { url: url.into(), method: method.into(), headers: vec![], body: vec![], timeout: Duration::from_secs(1) };
        assert!(n.http(mk("ftp://x", "GET")).unwrap_err().contains("http://"));
        assert!(n.http(mk("http://x", "TRACE")).unwrap_err().contains("unsupported"));
    }

    #[test]
    fn http_round_trip_against_a_local_server() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            for expected in ["hello", ""] {
                let (mut s, _) = listener.accept().unwrap();
                let mut buf = vec![0u8; 4096];
                let mut text = String::new();
                // Headers and body may arrive in separate segments.
                while !(text.contains("\r\n\r\n") && text.contains(expected)) {
                    let n = s.read(&mut buf).unwrap();
                    assert!(n > 0, "client closed early: {text}");
                    text.push_str(&String::from_utf8_lossy(&buf[..n]));
                }
                let (status, body) = if expected.is_empty() { ("404 Not Found", "missing") } else { ("200 OK", "pong") };
                let resp = format!("HTTP/1.1 {status}\r\nContent-Length: {}\r\nX-Test: yes\r\nConnection: close\r\n\r\n{body}", body.len());
                s.write_all(resp.as_bytes()).unwrap();
            }
        });
        let mut net = Net::new(true);
        let req = |method: &str, body: &str| HttpRequest {
            url: format!("http://127.0.0.1:{port}/ping"),
            method: method.into(),
            headers: vec![("X-Custom".into(), "1".into())],
            body: body.as_bytes().to_vec(),
            timeout: Duration::from_secs(5),
        };
        let id = net.http(req("post", "hello")).unwrap();
        let (rid, r) = wait(&mut net, |_, done| done.into_iter().next());
        assert_eq!(rid, id);
        assert!(r.ok && r.status == 200 && r.body == b"pong", "{r:?}");
        assert!(r.headers.iter().any(|(k, v)| k == "x-test" && v == "yes"));

        net.http(req("GET", "")).unwrap();
        let r = wait(&mut net, |_, done| done.into_iter().next()).1;
        assert!(!r.ok && r.status == 404 && r.body == b"missing" && r.error.is_none(), "{r:?}");
        server.join().unwrap();
    }

    #[test]
    fn http_connection_failure_reports_an_error() {
        let port = {
            let l = TcpListener::bind("127.0.0.1:0").unwrap();
            l.local_addr().unwrap().port()
        }; // listener dropped: nothing listens here any more
        let mut net = Net::new(true);
        let req = HttpRequest { url: format!("http://127.0.0.1:{port}/"), method: "GET".into(), headers: vec![], body: vec![], timeout: Duration::from_secs(2) };
        net.http(req).unwrap();
        let r = wait(&mut net, |_, done| done.into_iter().next()).1;
        assert!(!r.ok && r.status == 0 && r.error.is_some(), "{r:?}");
    }

    #[test]
    fn tcp_echo() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            let (mut s, _) = listener.accept().unwrap();
            let mut buf = [0u8; 64];
            let n = s.read(&mut buf).unwrap();
            s.write_all(&buf[..n]).unwrap();
            // dropping the stream closes the connection
        });
        let mut net = Net::new(true);
        let id = net.tcp_connect("127.0.0.1", port).unwrap();
        wait(&mut net, |n, _| (n.tcp_state(id).unwrap().0 == SockState::Open).then_some(()));
        net.tcp_send(id, b"ping\x00\xff").unwrap();
        let got = wait(&mut net, |n, _| n.tcp_recv(id));
        assert_eq!(got, b"ping\x00\xff");
        wait(&mut net, |n, _| (n.tcp_state(id).unwrap().0 == SockState::Closed).then_some(()));
        assert!(net.tcp_send(id, b"x").is_err());
        net.close(id);
        assert!(net.tcp_state(id).is_none());
        server.join().unwrap();
    }

    #[test]
    fn tcp_connect_failure_is_reported() {
        let port = {
            let l = TcpListener::bind("127.0.0.1:0").unwrap();
            l.local_addr().unwrap().port()
        };
        let mut net = Net::new(true);
        let id = net.tcp_connect("127.0.0.1", port).unwrap();
        wait(&mut net, |n, _| (n.tcp_state(id).unwrap().0 == SockState::Closed).then_some(()));
        assert!(net.tcp_state(id).unwrap().1.unwrap().contains("connect"));
    }

    #[test]
    fn udp_loopback() {
        let mut net = Net::new(true);
        let (a, _pa) = net.udp_bind(0).unwrap();
        let (b, pb) = net.udp_bind(0).unwrap();
        net.udp_send(a, "127.0.0.1", pb, b"hi there").unwrap();
        let (data, host, _port) = wait(&mut net, |n, _| n.udp_recv(b));
        assert_eq!((data.as_slice(), host.as_str()), (&b"hi there"[..], "127.0.0.1"));
        assert!(net.udp_recv(b).is_none());
        net.close(a);
        net.close(b);
        assert!(net.udp_send(a, "127.0.0.1", pb, b"x").is_err());
    }
}

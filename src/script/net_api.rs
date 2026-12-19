//! `net.*`: HTTP requests with callbacks, TCP client sockets and UDP sockets.
//! Everything is non-blocking; results are polled once per frame by the engine.

use crate::{
    net::{HttpRequest, HttpResult, MAX_DATAGRAM},
    shared::Shared,
};
use mlua::{Function, Lua, Table, Value};
use std::{rc::Rc, time::Duration};

/// Name of the registry table that maps request id -> Luau callback.
pub(super) const CALLBACKS: &str = "tiny_net_callbacks";

fn rt(e: impl ToString) -> mlua::Error {
    mlua::Error::runtime(e.to_string())
}

pub(super) fn install(lua: &Lua, sh: &Rc<Shared>) -> mlua::Result<()> {
    lua.set_named_registry_value(CALLBACKS, lua.create_table()?)?;
    let t = lua.create_table()?;

    let s = sh.clone();
    t.set("enabled", lua.create_function(move |_, ()| Ok(s.net.borrow().enabled()))?)?;

    // net.http({ url=, method="GET", headers={}, body="", timeout=15 }, callback) -> id
    // callback({ ok, status, body, headers, error })  runs on a later frame.
    let s = sh.clone();
    t.set("http", lua.create_function(move |lua, (opts, callback): (Table, Function)| {
        let url: String = opts.get("url").map_err(|_| rt("net.http: `url` is required"))?;
        let method = opts.get::<Option<String>>("method")?.unwrap_or_else(|| "GET".into());
        let body = match opts.get::<Value>("body")? {
            Value::Nil => Vec::new(),
            Value::String(b) => b.as_bytes().to_vec(),
            _ => return Err(rt("net.http: `body` must be a string (encode tables with require(\"@engine/json\"))")),
        };
        let mut headers = Vec::new();
        if let Some(h) = opts.get::<Option<Table>>("headers")? {
            for pair in h.pairs::<String, String>() {
                headers.push(pair?);
            }
        }
        let secs = opts.get::<Option<f64>>("timeout")?.unwrap_or(15.0);
        if !(secs.is_finite() && secs > 0.0) {
            return Err(rt("net.http: `timeout` must be a positive number of seconds"));
        }
        let req = HttpRequest { url, method, headers, body, timeout: Duration::from_secs_f64(secs.min(300.0)) };
        let id = s.net.borrow_mut().http(req).map_err(rt)?;
        let callbacks: Table = lua.named_registry_value(CALLBACKS)?;
        callbacks.set(id, callback)?;
        Ok(id)
    })?)?;

    // net.cancel(id): the request still finishes, but its callback is dropped.
    t.set("cancel", lua.create_function(move |lua, id: u32| {
        let callbacks: Table = lua.named_registry_value(CALLBACKS)?;
        callbacks.set(id, Value::Nil)?;
        Ok(())
    })?)?;

    // ---- TCP ----------------------------------------------------------------
    let s = sh.clone();
    t.set("tcp_connect", lua.create_function(move |_, (host, port): (String, u16)| {
        let r = s.net.borrow_mut().tcp_connect(&host, port).map_err(rt);
        r
    })?)?;

    let s = sh.clone();
    t.set("tcp_send", lua.create_function(move |_, (id, data): (u32, mlua::LuaString)| {
        let r = s.net.borrow_mut().tcp_send(id, &data.as_bytes()).map_err(rt);
        r
    })?)?;

    // net.tcp_recv(id) -> string?   everything received since the last call
    let s = sh.clone();
    t.set("tcp_recv", lua.create_function(move |lua, id: u32| {
        let got = s.net.borrow_mut().tcp_recv(id);
        match got {
            Some(bytes) => Ok(Value::String(lua.create_string(bytes)?)),
            None => Ok(Value::Nil),
        }
    })?)?;

    // net.tcp_state(id) -> "connecting" | "open" | "closed" | nil, error?
    let s = sh.clone();
    t.set("tcp_state", lua.create_function(move |_, id: u32| {
        let net = s.net.borrow();
        Ok(match net.tcp_state(id) {
            Some((state, err)) => (Some(state.as_str().to_string()), err.map(str::to_string)),
            None => (None, None),
        })
    })?)?;

    // ---- UDP ----------------------------------------------------------------
    // net.udp_bind(port?) -> id, local_port
    let s = sh.clone();
    t.set("udp_bind", lua.create_function(move |_, port: Option<u16>| {
        let r = s.net.borrow_mut().udp_bind(port.unwrap_or(0)).map_err(rt);
        r
    })?)?;

    let s = sh.clone();
    t.set("udp_send", lua.create_function(move |_, (id, host, port, data): (u32, String, u16, mlua::LuaString)| {
        let bytes = data.as_bytes();
        if bytes.len() > MAX_DATAGRAM {
            return Err(rt(format!("net.udp_send: datagram is {} bytes (limit {MAX_DATAGRAM})", bytes.len())));
        }
        let r = s.net.borrow_mut().udp_send(id, &host, port, &bytes).map_err(rt);
        r
    })?)?;

    // net.udp_recv(id) -> data, host, port   (one datagram per call; nil when empty)
    let s = sh.clone();
    t.set("udp_recv", lua.create_function(move |lua, id: u32| {
        let got = s.net.borrow_mut().udp_recv(id);
        match got {
            Some((data, host, port)) => Ok((Value::String(lua.create_string(data)?), Some(host), Some(port))),
            None => Ok((Value::Nil, None, None)),
        }
    })?)?;

    // net.close(id): any socket kind
    let s = sh.clone();
    t.set("close", lua.create_function(move |_, id: u32| {
        s.net.borrow_mut().close(id);
        Ok(())
    })?)?;

    lua.globals().set("net", t)?;
    Ok(())
}

/// Calls the callback registered for a finished request (if still wanted).
pub(super) fn deliver(lua: &Lua, id: u32, res: &HttpResult) -> mlua::Result<()> {
    let callbacks: Table = lua.named_registry_value(CALLBACKS)?;
    let Some(callback) = callbacks.get::<Option<Function>>(id)? else {
        return Ok(()); // cancelled
    };
    callbacks.set(id, Value::Nil)?;
    let t = lua.create_table()?;
    t.set("ok", res.ok)?;
    t.set("status", res.status)?;
    t.set("body", lua.create_string(&res.body)?)?;
    let headers = lua.create_table()?;
    for (k, v) in &res.headers {
        headers.set(k.as_str(), v.as_str())?;
    }
    t.set("headers", headers)?;
    if let Some(e) = &res.error {
        t.set("error", e.as_str())?;
    }
    callback.call::<()>(t)
}

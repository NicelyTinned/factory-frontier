//! Headless tests for project.toml, the audio API and the net API.
//! None of these need a GPU or a sound card.

use std::{
    io::{Read, Write},
    net::TcpListener,
    thread,
    time::{Duration, Instant},
};
use tiny_engine::{Engine, Vfs};

fn wav(rate: u32, samples: &[i16]) -> Vec<u8> {
    let data: Vec<u8> = samples.iter().flat_map(|s| s.to_le_bytes()).collect();
    let mut v = Vec::new();
    v.extend_from_slice(b"RIFF");
    v.extend_from_slice(&(36 + data.len() as u32).to_le_bytes());
    v.extend_from_slice(b"WAVEfmt ");
    v.extend_from_slice(&16u32.to_le_bytes());
    v.extend_from_slice(&1u16.to_le_bytes()); // PCM
    v.extend_from_slice(&1u16.to_le_bytes()); // mono
    v.extend_from_slice(&rate.to_le_bytes());
    v.extend_from_slice(&(rate * 2).to_le_bytes());
    v.extend_from_slice(&2u16.to_le_bytes());
    v.extend_from_slice(&16u16.to_le_bytes());
    v.extend_from_slice(b"data");
    v.extend_from_slice(&(data.len() as u32).to_le_bytes());
    v.extend_from_slice(&data);
    v
}

fn boot(files: Vec<(&str, Vec<u8>)>) -> Engine {
    let mut e = Engine::new(Vfs::memory(files));
    e.set_window(200.0, 100.0, 1.0);
    e.start();
    if let Some(err) = e.error() {
        panic!("script failed:\n{err}");
    }
    e
}

fn step(e: &mut Engine, frames: u32) {
    for _ in 0..frames {
        e.frame(1.0 / 60.0);
    }
    if let Some(err) = e.error() {
        panic!("script failed:\n{err}");
    }
}

// ---- project.toml ----------------------------------------------------------

#[test]
fn project_toml_configures_the_game() {
    let toml = r#"
        [app]
        name = "Space Cats"
        id = "space_cats"
        version = "2.3.4"
        company = "Whisker Works"
        [window]
        width = 1280
        height = 720
        vsync = false
        resolution = [320, 180]
        scale_mode = "integer"
    "#;
    let main = r#"
        assert(engine.project.name == "Space Cats")
        assert(engine.project.id == "space_cats")
        assert(engine.project.version == "2.3.4")
        assert(engine.project.company == "Whisker Works")
        local game = {}
        function game.load() assert(gfx.size() == 320) end
        return game
    "#;
    let mut e = boot(vec![("main.luau", main.into()), ("project.toml", toml.into())]);
    let c = e.config();
    assert_eq!((c.title.as_str(), c.width, c.height, c.vsync), ("Space Cats", 1280, 720, false));
    let d = e.shared().display.get();
    assert_eq!(d.virtual_size, Some((320, 180)));
    assert!(d.nearest, "integer scale mode defaults to nearest filtering");
    step(&mut e, 1);
}

#[test]
fn engine_config_in_main_overrides_project_toml() {
    let main = r#"engine.config({ title = "Override", width = 640 }) return {}"#;
    let toml = "[app]\nname = \"From TOML\"\n[window]\nwidth = 1000\nheight = 700";
    let e = boot(vec![("main.luau", main.into()), ("project.toml", toml.into())]);
    let c = e.config();
    assert_eq!((c.title.as_str(), c.width, c.height), ("Override", 640, 700));
}

#[test]
fn missing_or_broken_project_toml_uses_defaults() {
    let e = boot(vec![("main.luau", "return {}".into())]);
    assert_eq!(e.config().title, "tiny-engine");
    let e = boot(vec![("main.luau", "return {}".into()), ("project.toml", "[app".into())]);
    assert_eq!(e.config().width, 960);
}

// ---- audio -----------------------------------------------------------------

#[test]
fn audio_api_and_mixing() {
    let main = r#"
        local Audio = require("@engine/audio")
        local game = {}
        function game.load()
            local s = Audio.load("beep.wav")
            assert(math.abs(s.duration - 0.2) < 0.001, s.duration)
            assert(Audio.load("beep.wav")._id == s._id, "loads are cached")

            local v = s:play({ volume = 0.5, pan = 0, pitch = 1, bus = "sfx" })
            assert(v:is_playing())
            v:pause() v:resume()
            v:set({ volume = 0.5 })
            v:fade_to(0.5, 0.05)
            assert(audio.voices() == 1)

            local ok, err = pcall(function() s:play({ bus = "nope" }) end)
            assert(not ok and string.find(tostring(err), "unknown bus"), tostring(err))
            assert(not pcall(Audio.load, "missing.wav"))
            assert(not pcall(audio.play, 999))

            Audio.set_volume("music", 0.25)
            assert(Audio.get_volume("music") == 0.25)
            assert(Audio.get_volume() == 1)
            assert(not Audio.available(), "headless: no device")
        end
        return game
    "#;
    // 1600 samples of 0.5 amplitude at 8 kHz = 0.2 s.
    let e = boot(vec![("main.luau", main.into()), ("beep.wav", wav(8000, &vec![16384; 1600]))]);
    let audio = e.shared().audio.borrow();
    let mut out = vec![0.0f32; 2 * 160];
    audio.mixer().render(&mut out, 8000);
    // 0.5 sample * 0.5 volume, centred.
    assert!((out[0] - 0.25).abs() < 1e-3 && (out[1] - 0.25).abs() < 1e-3, "got {}", out[0]);
    drop(audio);

    // Stopping from Luau empties the mixer.
    let main = r#"
        local Audio = require("@engine/audio")
        local game = {}
        function game.load()
            local s = Audio.load("beep.wav")
            local v = s:play()
            v:stop()
            assert(not v:is_playing())
            s:play() s:play({ bus = "music" })
            Audio.stop_all("music")
            assert(audio.voices() == 1)
            Audio.play_music("beep.wav", { fade = 0 })
            assert(audio.voices() == 2)
            Audio.stop_music()
            Audio.stop_all()
            assert(audio.voices() == 0)
        end
        return game
    "#;
    boot(vec![("main.luau", main.into()), ("beep.wav", wav(8000, &vec![1000; 1600]))]);
}

// ---- net -------------------------------------------------------------------

#[test]
fn net_is_refused_unless_enabled_in_project_toml() {
    let main = r#"
        local game = {}
        function game.load()
            local ok, err = pcall(net.tcp_connect, "127.0.0.1", 1)
            assert(not ok and string.find(tostring(err), "project.toml"), tostring(err))
            assert(not pcall(net.http, { url = "http://127.0.0.1/" }, function() end))
            assert(not pcall(net.udp_bind, 0))
            assert(net.enabled() == false)
        end
        return game
    "#;
    boot(vec![("main.luau", main.into())]);
}

#[test]
fn http_tcp_and_udp_from_luau() {
    // Local servers: an HTTP responder and a TCP line echo.
    let http = TcpListener::bind("127.0.0.1:0").unwrap();
    let http_port = http.local_addr().unwrap().port();
    let http_thread = thread::spawn(move || {
        let (mut s, _) = http.accept().unwrap();
        let mut buf = vec![0u8; 4096];
        let mut seen = String::new();
        while !seen.contains("\r\n\r\n") {
            let n = s.read(&mut buf).unwrap();
            assert!(n > 0);
            seen.push_str(&String::from_utf8_lossy(&buf[..n]));
        }
        assert!(seen.starts_with("GET /scores"), "{seen}");
        let body = r#"{"best":42,"names":["a","b"]}"#;
        let resp = format!("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
        s.write_all(resp.as_bytes()).unwrap();
    });
    let echo = TcpListener::bind("127.0.0.1:0").unwrap();
    let echo_port = echo.local_addr().unwrap().port();
    let echo_thread = thread::spawn(move || {
        let (mut s, _) = echo.accept().unwrap();
        let mut buf = [0u8; 256];
        let n = s.read(&mut buf).unwrap();
        s.write_all(&buf[..n]).unwrap();
        thread::sleep(Duration::from_millis(100)); // keep the connection open briefly
    });

    let main = format!(
        r#"
        local Net = require("@engine/net")
        assert(Net.available())
        local game = {{}}
        local sock, a, b, sent, json, udp_a, udp_b
        local results = {{}}
        function game.load()
            Net.get_json("http://127.0.0.1:{http_port}/scores", function(data, res)
                assert(res.ok and res.status == 200, tostring(res.error))
                json = data
            end)
            sock = Net.tcp("127.0.0.1", {echo_port})
            udp_a = Net.udp()
            udp_b = Net.udp()
            -- cancelled requests never call back
            local id = Net.get("http://127.0.0.1:1/never", function() error("cancelled callback ran") end)
            Net.cancel(id)
        end
        function game.update(dt)
            if sock:is_open() and not sent then
                sock:send("hello\nworld")
                sent = true
                udp_a:send("127.0.0.1", udp_b.port, "dgram")
            end
            for _, line in sock:lines() do table.insert(results, line) end
            local data, host, port = udp_b:recv()
            if data then
                assert(data == "dgram" and host == "127.0.0.1" and port == udp_a.port)
                a = true
            end
            if json and a and #results >= 1 then
                assert(json.best == 42 and json.names[2] == "b")
                assert(results[1] == "hello")
                storage.set("done", "yes")
            end
        end
        return game
        "#
    );
    let toml = "[app]\nname = \"net test\"\n[permissions]\nnetwork = true\n";
    let mut e = boot(vec![("main.luau", main.into_bytes()), ("project.toml", toml.into())]);

    let start = Instant::now();
    loop {
        step(&mut e, 1);
        if e.shared().storage.borrow().get("done").unwrap().is_some() {
            break;
        }
        assert!(start.elapsed() < Duration::from_secs(10), "timed out: network results never arrived");
        thread::sleep(Duration::from_millis(5));
    }
    http_thread.join().unwrap();
    echo_thread.join().unwrap();
}

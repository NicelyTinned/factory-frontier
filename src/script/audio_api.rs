//! `audio.*`: load sounds, play them, control voices and buses.

use crate::{
    audio::mixer::{BUS_NAMES, PlayOpts, bus_index},
    shared::Shared,
};
use mlua::{Lua, Table};
use std::rc::Rc;

fn rt(e: impl ToString) -> mlua::Error {
    mlua::Error::runtime(e.to_string())
}

fn bus(name: &str, what: &str) -> mlua::Result<usize> {
    bus_index(name).ok_or_else(|| rt(format!("{what}: unknown bus '{name}' (use {})", BUS_NAMES.join(", "))))
}

pub(super) fn install(lua: &Lua, sh: &Rc<Shared>) -> mlua::Result<()> {
    let t = lua.create_table()?;

    // audio.load(path) -> sound      (.wav / .ogg from the game files; cached)
    let s = sh.clone();
    t.set("load", lua.create_function(move |_, path: String| {
        let r = s.audio.borrow_mut().load(&s.vfs, &path).map_err(rt);
        r
    })?)?;

    // audio.duration(sound) -> seconds
    let s = sh.clone();
    t.set("duration", lua.create_function(move |_, sound: u32| {
        let snd = s.audio.borrow().sound(sound).ok_or_else(|| rt(format!("audio.duration: invalid sound {sound}")))?;
        Ok(snd.duration())
    })?)?;

    // audio.play(sound, { volume, pan, pitch, loop, bus }) -> voice
    let s = sh.clone();
    t.set("play", lua.create_function(move |_, (sound, opts): (u32, Option<Table>)| {
        let snd = s.audio.borrow().sound(sound).ok_or_else(|| rt(format!("audio.play: invalid sound {sound}")))?;
        let mut o = PlayOpts::default();
        if let Some(t) = opts {
            if let Some(v) = t.get::<Option<f32>>("volume")? {
                o.volume = v.max(0.0);
            }
            if let Some(v) = t.get::<Option<f32>>("pan")? {
                o.pan = v.clamp(-1.0, 1.0);
            }
            if let Some(v) = t.get::<Option<f32>>("pitch")? {
                o.pitch = v.clamp(0.05, 8.0);
            }
            if let Some(v) = t.get::<Option<bool>>("loop")? {
                o.looping = v;
            }
            if let Some(name) = t.get::<Option<String>>("bus")? {
                o.bus = bus(&name, "audio.play")?;
            }
        }
        let id = s.audio.borrow().mixer().play(snd, o);
        Ok(id)
    })?)?;

    let s = sh.clone();
    t.set("stop", lua.create_function(move |_, voice: u32| {
        s.audio.borrow().mixer().stop(voice);
        Ok(())
    })?)?;

    // audio.pause(voice, paused?)    paused defaults to true
    let s = sh.clone();
    t.set("pause", lua.create_function(move |_, (voice, paused): (u32, Option<bool>)| {
        s.audio.borrow().mixer().pause(voice, paused.unwrap_or(true));
        Ok(())
    })?)?;

    // audio.set(voice, { volume, pan, pitch, loop })
    let s = sh.clone();
    t.set("set", lua.create_function(move |_, (voice, opts): (u32, Table)| {
        let volume = opts.get::<Option<f32>>("volume")?;
        let pan = opts.get::<Option<f32>>("pan")?;
        let pitch = opts.get::<Option<f32>>("pitch")?;
        let looping = opts.get::<Option<bool>>("loop")?;
        s.audio.borrow().mixer().set(voice, volume, pan, pitch, looping);
        Ok(())
    })?)?;

    // audio.fade(voice, to_volume, seconds, stop_when_done?)
    let s = sh.clone();
    t.set("fade", lua.create_function(move |_, (voice, to, secs, stop): (u32, f32, f32, Option<bool>)| {
        s.audio.borrow().mixer().fade(voice, to, secs, stop.unwrap_or(false));
        Ok(())
    })?)?;

    let s = sh.clone();
    t.set("is_playing", lua.create_function(move |_, voice: u32| {
        let playing = s.audio.borrow().mixer().is_playing(voice);
        Ok(playing)
    })?)?;

    // audio.stop_all(bus?)
    let s = sh.clone();
    t.set("stop_all", lua.create_function(move |_, name: Option<String>| {
        let b = match name {
            Some(n) => Some(bus(&n, "audio.stop_all")?),
            None => None,
        };
        s.audio.borrow().mixer().stop_all(b);
        Ok(())
    })?)?;

    // audio.set_volume(bus | nil, volume)   nil = master
    let s = sh.clone();
    t.set("set_volume", lua.create_function(move |_, (name, volume): (Option<String>, f32)| {
        let b = match name {
            Some(n) => Some(bus(&n, "audio.set_volume")?),
            None => None,
        };
        let audio = s.audio.borrow();
        let mut m = audio.mixer();
        match b {
            Some(b) => m.set_bus(b, volume),
            None => m.set_master(volume),
        }
        Ok(())
    })?)?;

    // audio.get_volume(bus | nil) -> volume
    let s = sh.clone();
    t.set("get_volume", lua.create_function(move |_, name: Option<String>| {
        let b = match name {
            Some(n) => Some(bus(&n, "audio.get_volume")?),
            None => None,
        };
        let audio = s.audio.borrow();
        let m = audio.mixer();
        Ok(match b {
            Some(b) => m.bus(b),
            None => m.master(),
        })
    })?)?;

    // audio.available() -> true when a sound device is open
    let s = sh.clone();
    t.set("available", lua.create_function(move |_, ()| Ok(s.audio.borrow().has_device()))?)?;

    // audio.voices() -> number of voices currently playing
    let s = sh.clone();
    t.set("voices", lua.create_function(move |_, ()| {
        let n = s.audio.borrow().mixer().voice_count();
        Ok(n)
    })?)?;

    lua.globals().set("audio", t)?;
    Ok(())
}

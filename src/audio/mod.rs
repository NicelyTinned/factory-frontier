//! Sound: a small software mixer behind a cpal output stream.
//!
//! * [`mixer`]: voices, buses, fades (pure, unit-tested).
//! * [`decode`]: WAV and Ogg Vorbis decoding into 16-bit PCM.
//! * `output`: the device callback (feature `audio-device`).
//!
//! Without a device (headless runs, tests, machines with no sound card, or
//! `[permissions] audio = false`) everything still works, silently: voices
//! advance only when something calls [`Mixer::render`].

pub mod decode;
pub mod mixer;
#[cfg(feature = "audio-device")]
mod output;

#[cfg(not(feature = "audio-device"))]
mod output {
    use super::mixer::Mixer;
    use std::sync::{Arc, Mutex};

    pub struct Output {
        pub rate: u32,
    }

    pub fn start(_: Arc<Mutex<Mixer>>) -> Result<Output, String> {
        Err("built without the `audio-device` cargo feature".into())
    }
}

use crate::vfs::Vfs;
use mixer::{Mixer, Sound};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex, MutexGuard},
};

/// Most sounds one game may keep loaded.
const MAX_SOUNDS: usize = 4096;

pub struct Audio {
    mixer: Arc<Mutex<Mixer>>,
    sounds: Vec<Arc<Sound>>,
    by_path: HashMap<String, u32>,
    output: Option<output::Output>,
}

impl Default for Audio {
    fn default() -> Self {
        Self::silent()
    }
}

impl Audio {
    /// An audio system with no device attached.
    pub fn silent() -> Self {
        Self { mixer: Arc::new(Mutex::new(Mixer::new())), sounds: Vec::new(), by_path: HashMap::new(), output: None }
    }

    /// Opens the default output device. On failure the system stays silent.
    pub fn open_device(&mut self) -> Result<(), String> {
        if self.output.is_some() {
            return Ok(());
        }
        self.output = Some(output::start(self.mixer.clone())?);
        Ok(())
    }

    pub fn has_device(&self) -> bool {
        self.output.is_some()
    }

    pub fn mixer(&self) -> MutexGuard<'_, Mixer> {
        self.mixer.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Loads (or returns the cached) sound for a game file. Handles start at 1.
    pub fn load(&mut self, vfs: &Vfs, path: &str) -> Result<u32, String> {
        if let Some(h) = self.by_path.get(path) {
            return Ok(*h);
        }
        if self.sounds.len() >= MAX_SOUNDS {
            return Err(format!("too many sounds loaded (limit {MAX_SOUNDS})"));
        }
        let bytes = vfs.read(path).ok_or_else(|| format!("audio file '{path}' not found"))?;
        let sound = decode::decode(&bytes).map_err(|e| format!("{path}: {e}"))?;
        Ok(self.add(path.to_string(), sound))
    }

    /// Registers an already-decoded sound under `key`.
    pub fn add(&mut self, key: String, sound: Sound) -> u32 {
        self.sounds.push(Arc::new(sound));
        let handle = self.sounds.len() as u32;
        self.by_path.insert(key, handle);
        handle
    }

    pub fn sound(&self, handle: u32) -> Option<Arc<Sound>> {
        self.sounds.get((handle as usize).checked_sub(1)?).cloned()
    }

    /// Silences output while the app is in the background.
    pub fn set_suspended(&self, suspended: bool) {
        self.mixer().set_suspended(suspended);
    }
}

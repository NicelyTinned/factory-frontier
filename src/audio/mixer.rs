//! The software mixer: voices, buses, fades. Pure data in, samples out, so it
//! is deterministic and testable without an audio device. The device callback
//! (see `output.rs`) just calls [`Mixer::render`].

use std::sync::Arc;

pub const BUS_NAMES: [&str; 4] = ["sfx", "music", "voice", "ui"];
pub const MAX_VOICES: usize = 64;

pub fn bus_index(name: &str) -> Option<usize> {
    BUS_NAMES.iter().position(|b| *b == name)
}

/// Decoded audio kept as 16-bit PCM (half the memory of f32).
pub struct Sound {
    pub rate: u32,
    /// 1 or 2.
    pub channels: u8,
    /// Interleaved samples.
    pub data: Vec<i16>,
}

impl Sound {
    pub fn frames(&self) -> usize {
        self.data.len() / self.channels.max(1) as usize
    }

    pub fn duration(&self) -> f32 {
        if self.rate == 0 { 0.0 } else { self.frames() as f32 / self.rate as f32 }
    }

    #[inline]
    fn frame(&self, i: usize) -> (f32, f32) {
        const K: f32 = 1.0 / 32768.0;
        if self.channels == 1 {
            let s = self.data[i] as f32 * K;
            (s, s)
        } else {
            (self.data[i * 2] as f32 * K, self.data[i * 2 + 1] as f32 * K)
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct PlayOpts {
    pub volume: f32,
    /// -1 (left) .. 1 (right).
    pub pan: f32,
    /// Playback speed multiplier (also changes pitch).
    pub pitch: f32,
    pub looping: bool,
    pub bus: usize,
}

impl Default for PlayOpts {
    fn default() -> Self {
        Self { volume: 1.0, pan: 0.0, pitch: 1.0, looping: false, bus: 0 }
    }
}

#[derive(Clone, Copy)]
struct Fade {
    target: f32,
    /// Volume change per output frame.
    delta: f32,
    frames_left: u32,
    stop: bool,
}

struct Voice {
    id: u32,
    sound: Arc<Sound>,
    /// Position in source frames.
    pos: f64,
    volume: f32,
    pan: f32,
    pitch: f32,
    looping: bool,
    bus: usize,
    paused: bool,
    fade: Option<Fade>,
    done: bool,
}

pub struct Mixer {
    voices: Vec<Voice>,
    next_id: u32,
    master: f32,
    buses: [f32; 4],
    /// Whole mixer paused (app in the background): silence, nothing advances.
    suspended: bool,
    /// Output sample rate used by `fade` to convert seconds to frames.
    out_rate: u32,
}

impl Default for Mixer {
    fn default() -> Self {
        Self::new()
    }
}

#[inline]
fn pan_gains(pan: f32) -> (f32, f32) {
    let p = pan.clamp(-1.0, 1.0);
    ((1.0 - p).min(1.0), (1.0 + p).min(1.0))
}

impl Mixer {
    pub fn new() -> Self {
        Self { voices: Vec::new(), next_id: 1, master: 1.0, buses: [1.0; 4], suspended: false, out_rate: 48_000 }
    }

    pub fn set_output_rate(&mut self, rate: u32) {
        self.out_rate = rate.max(1);
    }

    /// Starts a sound and returns its voice id. At the voice limit the oldest
    /// voice is stolen.
    pub fn play(&mut self, sound: Arc<Sound>, o: PlayOpts) -> u32 {
        if self.voices.len() >= MAX_VOICES {
            self.voices.remove(0);
        }
        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(1).max(1);
        self.voices.push(Voice {
            id,
            sound,
            pos: 0.0,
            volume: o.volume.max(0.0),
            pan: o.pan.clamp(-1.0, 1.0),
            pitch: o.pitch.clamp(0.05, 8.0),
            looping: o.looping,
            bus: o.bus.min(BUS_NAMES.len() - 1),
            paused: false,
            fade: None,
            done: false,
        });
        id
    }

    fn voice_mut(&mut self, id: u32) -> Option<&mut Voice> {
        self.voices.iter_mut().find(|v| v.id == id && !v.done)
    }

    pub fn is_playing(&self, id: u32) -> bool {
        self.voices.iter().any(|v| v.id == id && !v.done)
    }

    pub fn voice_count(&self) -> usize {
        self.voices.iter().filter(|v| !v.done).count()
    }

    pub fn stop(&mut self, id: u32) {
        self.voices.retain(|v| v.id != id);
    }

    /// Stops every voice, or only those on one bus.
    pub fn stop_all(&mut self, bus: Option<usize>) {
        match bus {
            None => self.voices.clear(),
            Some(b) => self.voices.retain(|v| v.bus != b),
        }
    }

    pub fn pause(&mut self, id: u32, paused: bool) {
        if let Some(v) = self.voice_mut(id) {
            v.paused = paused;
        }
    }

    pub fn set(&mut self, id: u32, volume: Option<f32>, pan: Option<f32>, pitch: Option<f32>, looping: Option<bool>) {
        if let Some(v) = self.voice_mut(id) {
            if let Some(x) = volume {
                v.volume = x.max(0.0);
                v.fade = None;
            }
            if let Some(x) = pan {
                v.pan = x.clamp(-1.0, 1.0);
            }
            if let Some(x) = pitch {
                v.pitch = x.clamp(0.05, 8.0);
            }
            if let Some(x) = looping {
                v.looping = x;
            }
        }
    }

    /// Ramps a voice's volume to `target` over `seconds`; optionally stops it
    /// when the ramp ends (fade-out).
    pub fn fade(&mut self, id: u32, target: f32, seconds: f32, stop: bool) {
        let rate = self.out_rate as f32;
        if let Some(v) = self.voice_mut(id) {
            let target = target.max(0.0);
            let frames = (seconds.max(0.0) * rate).max(1.0) as u32;
            v.fade = Some(Fade { target, delta: (target - v.volume) / frames as f32, frames_left: frames, stop });
        }
    }

    pub fn set_master(&mut self, volume: f32) {
        self.master = volume.max(0.0);
    }

    pub fn set_bus(&mut self, bus: usize, volume: f32) {
        if let Some(b) = self.buses.get_mut(bus) {
            *b = volume.max(0.0);
        }
    }

    pub fn master(&self) -> f32 {
        self.master
    }

    pub fn bus(&self, bus: usize) -> f32 {
        self.buses.get(bus).copied().unwrap_or(1.0)
    }

    pub fn set_suspended(&mut self, s: bool) {
        self.suspended = s;
    }

    /// Fills `out` (interleaved stereo, f32) with the next block of audio.
    pub fn render(&mut self, out: &mut [f32], out_rate: u32) {
        out.fill(0.0);
        self.out_rate = out_rate.max(1);
        if self.suspended {
            return;
        }
        let frames = out.len() / 2;
        let master = self.master;
        let buses = self.buses;
        for v in self.voices.iter_mut() {
            if v.paused || v.done {
                continue;
            }
            let len = v.sound.frames();
            if len == 0 {
                v.done = true;
                continue;
            }
            let step = v.sound.rate as f64 / out_rate.max(1) as f64 * v.pitch as f64;
            let base = master * buses[v.bus];
            let (gl, gr) = pan_gains(v.pan);
            let mut pos = v.pos;
            for n in 0..frames {
                if pos >= len as f64 {
                    if v.looping {
                        pos %= len as f64;
                    } else {
                        v.done = true;
                        break;
                    }
                }
                let i0 = pos as usize;
                let frac = (pos - i0 as f64) as f32;
                let i1 = if i0 + 1 < len {
                    i0 + 1
                } else if v.looping {
                    0
                } else {
                    i0
                };
                let (l0, r0) = v.sound.frame(i0);
                let (l1, r1) = v.sound.frame(i1);
                let l = l0 + (l1 - l0) * frac;
                let r = r0 + (r1 - r0) * frac;
                if let Some(mut f) = v.fade {
                    f.frames_left -= 1;
                    if f.frames_left == 0 {
                        // Snap to the target: no float drift at the end of a ramp.
                        v.volume = f.target;
                        v.fade = None;
                        if f.stop {
                            v.done = true;
                        }
                    } else {
                        v.volume += f.delta;
                        v.fade = Some(f);
                    }
                }
                let g = base * v.volume;
                out[2 * n] += l * g * gl;
                out[2 * n + 1] += r * g * gr;
                pos += step;
                if v.done {
                    break;
                }
            }
            v.pos = pos;
        }
        self.voices.retain(|v| !v.done);
        for s in out.iter_mut() {
            *s = s.clamp(-1.0, 1.0);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(frames: usize, value: i16) -> Arc<Sound> {
        Arc::new(Sound { rate: 48_000, channels: 1, data: vec![value; frames] })
    }

    #[test]
    fn plays_to_the_end_then_frees_the_voice() {
        let mut m = Mixer::new();
        let id = m.play(tone(100, 16384), PlayOpts::default());
        assert!(m.is_playing(id));
        let mut out = vec![0.0; 2 * 64];
        m.render(&mut out, 48_000);
        assert!((out[0] - 0.5).abs() < 1e-4 && (out[1] - 0.5).abs() < 1e-4, "{}", out[0]);
        m.render(&mut out, 48_000); // 36 frames left, then silence
        assert!(out[2 * 35] > 0.4 && out[2 * 40] == 0.0);
        assert!(!m.is_playing(id));
    }

    #[test]
    fn looping_never_ends() {
        let mut m = Mixer::new();
        let id = m.play(tone(10, 8192), PlayOpts { looping: true, ..Default::default() });
        let mut out = vec![0.0; 2 * 1000];
        m.render(&mut out, 48_000);
        assert!(m.is_playing(id));
        assert!(out[2 * 999] > 0.2);
    }

    #[test]
    fn pan_volume_and_buses() {
        let mut m = Mixer::new();
        m.play(tone(100, 16384), PlayOpts { pan: -1.0, volume: 0.5, ..Default::default() });
        let mut out = vec![0.0; 2 * 4];
        m.render(&mut out, 48_000);
        assert!((out[0] - 0.25).abs() < 1e-4, "left {}", out[0]);
        assert_eq!(out[1], 0.0, "hard left leaves the right channel silent");
        m.set_bus(0, 0.0);
        m.render(&mut out, 48_000);
        assert_eq!(out[0], 0.0, "muted bus");
        assert_eq!(bus_index("music"), Some(1));
        assert_eq!(bus_index("nope"), None);
    }

    #[test]
    fn pitch_changes_the_playback_length() {
        let mut m = Mixer::new();
        let id = m.play(tone(100, 1000), PlayOpts { pitch: 2.0, ..Default::default() });
        let mut out = vec![0.0; 2 * 40];
        m.render(&mut out, 48_000); // 40 frames at 2x consumes 80 source frames
        assert!(m.is_playing(id));
        m.render(&mut out, 48_000); // finishes after ~10 more frames
        assert!(!m.is_playing(id));
    }

    #[test]
    fn fade_out_stops_the_voice() {
        let mut m = Mixer::new();
        m.set_output_rate(1000);
        let id = m.play(tone(10_000, 16384), PlayOpts { looping: true, ..Default::default() });
        m.fade(id, 0.0, 0.1, true); // 100 frames at 1 kHz
        let mut out = vec![0.0; 2 * 50];
        m.render(&mut out, 1000);
        assert!(m.is_playing(id) && out[2 * 49] < out[0], "fading");
        m.render(&mut out, 1000);
        assert!(!m.is_playing(id));
    }

    #[test]
    fn controls_stop_pause_suspend_and_voice_limit() {
        let mut m = Mixer::new();
        let a = m.play(tone(1000, 1000), PlayOpts::default());
        m.pause(a, true);
        let mut out = vec![0.0; 2 * 8];
        m.render(&mut out, 48_000);
        assert!(out.iter().all(|s| *s == 0.0));
        m.pause(a, false);
        m.set_suspended(true);
        m.render(&mut out, 48_000);
        assert!(out.iter().all(|s| *s == 0.0));
        m.set_suspended(false);
        m.stop(a);
        assert!(!m.is_playing(a));
        for _ in 0..MAX_VOICES + 10 {
            m.play(tone(10, 1), PlayOpts::default());
        }
        assert_eq!(m.voice_count(), MAX_VOICES);
        m.stop_all(Some(0));
        assert_eq!(m.voice_count(), 0);
    }

    #[test]
    fn output_is_clamped() {
        let mut m = Mixer::new();
        for _ in 0..4 {
            m.play(tone(100, 32767), PlayOpts::default());
        }
        let mut out = vec![0.0; 8];
        m.render(&mut out, 48_000);
        assert!(out.iter().all(|s| (-1.0..=1.0).contains(s)));
    }
}

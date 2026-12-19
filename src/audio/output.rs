//! Audio device output through cpal (WASAPI / CoreAudio / ALSA / Oboe).
//! Only compiled with the `audio-device` feature (on by default).

use super::mixer::Mixer;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::sync::{Arc, Mutex};

/// Keeps the stream alive; dropping it closes the device.
pub struct Output {
    _stream: cpal::Stream,
    pub rate: u32,
}

pub fn start(mixer: Arc<Mutex<Mixer>>) -> Result<Output, String> {
    let host = cpal::default_host();
    let device = host.default_output_device().ok_or("no audio output device")?;
    let supported = device.default_output_config().map_err(|e| format!("audio config: {e}"))?;
    let rate = supported.sample_rate().0;
    let channels = supported.channels() as usize;
    let format = supported.sample_format();
    let config: cpal::StreamConfig = supported.into();
    mixer.lock().unwrap_or_else(|e| e.into_inner()).set_output_rate(rate);

    let stream = match format {
        cpal::SampleFormat::F32 => build::<f32>(&device, &config, mixer, rate, channels),
        cpal::SampleFormat::I16 => build::<i16>(&device, &config, mixer, rate, channels),
        cpal::SampleFormat::U16 => build::<u16>(&device, &config, mixer, rate, channels),
        other => Err(format!("unsupported audio sample format {other:?}")),
    }?;
    stream.play().map_err(|e| format!("audio start: {e}"))?;
    Ok(Output { _stream: stream, rate })
}

fn build<T>(
    device: &cpal::Device,
    config: &cpal::StreamConfig,
    mixer: Arc<Mutex<Mixer>>,
    rate: u32,
    channels: usize,
) -> Result<cpal::Stream, String>
where
    T: cpal::SizedSample + cpal::FromSample<f32>,
{
    let mut scratch: Vec<f32> = Vec::new();
    device
        .build_output_stream(
            config,
            move |data: &mut [T], _| {
                let frames = data.len() / channels.max(1);
                scratch.resize(frames * 2, 0.0);
                match mixer.lock() {
                    Ok(mut m) => m.render(&mut scratch, rate),
                    Err(poisoned) => poisoned.into_inner().render(&mut scratch, rate),
                }
                for (i, frame) in data.chunks_mut(channels.max(1)).enumerate() {
                    for (c, out) in frame.iter_mut().enumerate() {
                        // Stereo mix into the first two channels; any others stay silent.
                        let v = if c < 2 { scratch[i * 2 + c] } else { 0.0 };
                        *out = <T as cpal::Sample>::from_sample(v);
                    }
                }
            },
            |e| log::error!("audio stream error: {e}"),
            None,
        )
        .map_err(|e| format!("audio stream: {e}"))
}

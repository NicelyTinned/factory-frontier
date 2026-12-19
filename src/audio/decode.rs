//! Decoders: WAV (PCM 8/16/24/32-bit and 32-bit float) and Ogg Vorbis.

use super::mixer::Sound;

/// Longest sound we will decode into memory (stereo frames; ~7.5 min @ 44.1 kHz).
pub const MAX_FRAMES: usize = 20_000_000;

pub fn decode(bytes: &[u8]) -> Result<Sound, String> {
    if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WAVE" {
        decode_wav(bytes)
    } else if bytes.len() >= 4 && &bytes[0..4] == b"OggS" {
        decode_ogg(bytes)
    } else {
        Err("unsupported audio format (use .wav or .ogg)".into())
    }
}

fn u16le(b: &[u8], at: usize) -> u16 {
    u16::from_le_bytes([b[at], b[at + 1]])
}

fn u32le(b: &[u8], at: usize) -> u32 {
    u32::from_le_bytes([b[at], b[at + 1], b[at + 2], b[at + 3]])
}

fn check_len(frames: usize) -> Result<(), String> {
    if frames > MAX_FRAMES {
        Err(format!("sound is too long ({frames} frames, limit {MAX_FRAMES})"))
    } else {
        Ok(())
    }
}

pub fn decode_wav(b: &[u8]) -> Result<Sound, String> {
    let (mut fmt, mut data): (Option<(u16, u16, u32, u16)>, Option<&[u8]>) = (None, None);
    let mut at = 12;
    while at + 8 <= b.len() {
        let id = &b[at..at + 4];
        let size = u32le(b, at + 4) as usize;
        let body = at + 8;
        let end = body.saturating_add(size).min(b.len()); // tolerate streamed files with a bogus size
        if id == b"fmt " && end - body >= 16 {
            let mut tag = u16le(b, body);
            let (channels, rate, bits) = (u16le(b, body + 2), u32le(b, body + 4), u16le(b, body + 14));
            if tag == 0xFFFE && end - body >= 26 {
                tag = u16le(b, body + 24); // WAVE_FORMAT_EXTENSIBLE: real tag is the sub-format's first word
            }
            fmt = Some((tag, channels, rate, bits));
        } else if id == b"data" {
            data = Some(&b[body..end]);
        }
        at = body.saturating_add(size).saturating_add(size & 1);
    }
    let (tag, channels, rate, bits) = fmt.ok_or("wav: missing fmt chunk")?;
    let data = data.ok_or("wav: missing data chunk")?;
    if channels == 0 || rate == 0 {
        return Err("wav: invalid header".into());
    }
    let bytes_per = (bits as usize).div_ceil(8);
    if bytes_per == 0 {
        return Err("wav: invalid bit depth".into());
    }
    let channels = channels as usize;
    let frames = data.len() / (bytes_per * channels);
    check_len(frames)?;

    let sample = |p: &[u8]| -> Result<i16, String> {
        Ok(match (tag, bits) {
            (1, 8) => ((p[0] as i16) - 128) << 8,
            (1, 16) => i16::from_le_bytes([p[0], p[1]]),
            (1, 24) => i16::from_le_bytes([p[1], p[2]]),
            (1, 32) => i16::from_le_bytes([p[2], p[3]]),
            (3, 32) => (f32::from_le_bytes([p[0], p[1], p[2], p[3]]).clamp(-1.0, 1.0) * 32767.0) as i16,
            _ => return Err(format!("wav: unsupported encoding (format {tag}, {bits}-bit)")),
        })
    };

    let out_channels = if channels == 1 { 1 } else { 2 };
    let mut out = Vec::with_capacity(frames * out_channels);
    for f in 0..frames {
        let base = f * bytes_per * channels;
        out.push(sample(&data[base..base + bytes_per])?);
        if out_channels == 2 {
            out.push(sample(&data[base + bytes_per..base + 2 * bytes_per])?);
        }
    }
    Ok(Sound { rate, channels: out_channels as u8, data: out })
}

pub fn decode_ogg(bytes: &[u8]) -> Result<Sound, String> {
    let mut reader = lewton::inside_ogg::OggStreamReader::new(std::io::Cursor::new(bytes)).map_err(|e| format!("ogg: {e}"))?;
    let src_channels = reader.ident_hdr.audio_channels as usize;
    let rate = reader.ident_hdr.audio_sample_rate;
    if src_channels == 0 || rate == 0 {
        return Err("ogg: invalid header".into());
    }
    let out_channels = if src_channels == 1 { 1 } else { 2 };
    let mut out: Vec<i16> = Vec::new();
    loop {
        match reader.read_dec_packet_itl() {
            Ok(Some(packet)) => {
                if out_channels == src_channels {
                    out.extend_from_slice(&packet);
                } else {
                    // Keep the first two channels of surround files.
                    for frame in packet.chunks_exact(src_channels) {
                        out.extend_from_slice(&frame[..2]);
                    }
                }
                check_len(out.len() / out_channels)?;
            }
            Ok(None) => break,
            Err(e) => return Err(format!("ogg: {e}")),
        }
    }
    Ok(Sound { rate, channels: out_channels as u8, data: out })
}

#[cfg(test)]
pub fn make_wav(channels: u16, rate: u32, bits: u16, float: bool, samples: &[u8]) -> Vec<u8> {
    let mut v = Vec::new();
    let block = channels * bits / 8;
    v.extend_from_slice(b"RIFF");
    v.extend_from_slice(&(36 + samples.len() as u32).to_le_bytes());
    v.extend_from_slice(b"WAVEfmt ");
    v.extend_from_slice(&16u32.to_le_bytes());
    v.extend_from_slice(&(if float { 3u16 } else { 1u16 }).to_le_bytes());
    v.extend_from_slice(&channels.to_le_bytes());
    v.extend_from_slice(&rate.to_le_bytes());
    v.extend_from_slice(&(rate * block as u32).to_le_bytes());
    v.extend_from_slice(&block.to_le_bytes());
    v.extend_from_slice(&bits.to_le_bytes());
    v.extend_from_slice(b"data");
    v.extend_from_slice(&(samples.len() as u32).to_le_bytes());
    v.extend_from_slice(samples);
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wav_16_bit_mono_and_stereo() {
        let mono = make_wav(1, 22_050, 16, false, &[0x00, 0x40, 0x00, 0xC0]);
        let s = decode(&mono).unwrap();
        assert_eq!((s.rate, s.channels, s.frames()), (22_050, 1, 2));
        assert_eq!(s.data, vec![16384, -16384]);

        let stereo = make_wav(2, 44_100, 16, false, &[1, 0, 2, 0, 3, 0, 4, 0]);
        let s = decode(&stereo).unwrap();
        assert_eq!((s.channels, s.frames(), s.data.clone()), (2, 2, vec![1, 2, 3, 4]));
        assert!((s.duration() - 2.0 / 44_100.0).abs() < 1e-9);
    }

    #[test]
    fn wav_8_24_and_float() {
        assert_eq!(decode(&make_wav(1, 8000, 8, false, &[128, 255, 0])).unwrap().data, vec![0, 32512, -32768]);
        let s24 = make_wav(1, 8000, 24, false, &[0x00, 0x00, 0x40, 0x00, 0x00, 0xC0]);
        assert_eq!(decode(&s24).unwrap().data, vec![16384, -16384]);
        let mut f = Vec::new();
        for x in [0.5f32, -1.0, 2.0] {
            f.extend_from_slice(&x.to_le_bytes());
        }
        assert_eq!(decode(&make_wav(1, 8000, 32, true, &f)).unwrap().data, vec![16383, -32767, 32767]);
    }

    #[test]
    fn rejects_garbage_and_truncation() {
        assert!(decode(b"nope").is_err());
        assert!(decode(b"RIFF\0\0\0\0WAVE").is_err()); // no chunks
        let mut w = make_wav(1, 8000, 16, false, &[0, 0, 0, 0]);
        w.truncate(w.len() - 3); // truncated data chunk still decodes the whole frames present
        assert_eq!(decode(&w).unwrap().frames(), 0);
        let adpcm = {
            let mut w = make_wav(1, 8000, 16, false, &[0, 0]);
            w[20] = 2; // MS ADPCM tag
            w
        };
        assert!(decode(&adpcm).unwrap_err().contains("unsupported encoding"));
    }
}

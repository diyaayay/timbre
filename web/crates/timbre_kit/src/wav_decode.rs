//! WAV reader, the inverse of `wav.rs`. Same restriction: 16-bit mono PCM,
//! because that is the only thing this app ever writes.
//!
//! Walks the RIFF chunks rather than assuming the canonical 44-byte header,
//! so files with a `LIST` or `fact` chunk still decode. The parsing itself
//! is a plain Rust function so it is unit tested natively; the wasm-bindgen
//! wrapper only converts the error into a JavaScript exception.

use wasm_bindgen::prelude::*;

/// A decoded clip: samples in -1.0..=1.0 plus the rate they were recorded at.
#[wasm_bindgen]
pub struct DecodedWav {
    samples: Vec<f32>,
    sample_rate: u32,
}

#[wasm_bindgen]
impl DecodedWav {
    #[wasm_bindgen(getter)]
    pub fn sample_rate(&self) -> u32 {
        self.sample_rate
    }

    /// Copies the samples out as a `Float32Array`.
    pub fn samples(&self) -> Vec<f32> {
        self.samples.clone()
    }
}

/// Decode a 16-bit mono PCM WAV. Throws in JavaScript on any other format.
#[wasm_bindgen]
pub fn decode_wav(bytes: &[u8]) -> Result<DecodedWav, JsError> {
    parse_wav(bytes)
        .map(|(samples, sample_rate)| DecodedWav {
            samples,
            sample_rate,
        })
        .map_err(|e| JsError::new(&e))
}

struct Fmt {
    format: u16,
    channels: u16,
    sample_rate: u32,
    bits: u16,
}

/// The decoder itself: samples in -1.0..=1.0 and the sample rate, or why the
/// bytes are not a 16-bit mono PCM WAV. Callers outside the browser use this
/// directly, since the JavaScript error type only exists in WebAssembly.
pub fn parse_wav(bytes: &[u8]) -> Result<(Vec<f32>, u32), String> {
    if bytes.len() < 12 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return Err("not a RIFF/WAVE file".into());
    }

    let mut fmt: Option<Fmt> = None;
    let mut data: Option<&[u8]> = None;
    let mut pos = 12;

    while pos + 8 <= bytes.len() && (fmt.is_none() || data.is_none()) {
        let id = &bytes[pos..pos + 4];
        let size = u32_at(bytes, pos + 4) as usize;
        let body_start = pos + 8;
        // A truncated file may claim more than remains; take what is there.
        let body = &bytes[body_start..body_start.saturating_add(size).min(bytes.len())];

        match id {
            b"fmt " if body.len() >= 16 => {
                fmt = Some(Fmt {
                    format: u16_at(body, 0),
                    channels: u16_at(body, 2),
                    sample_rate: u32_at(body, 4),
                    bits: u16_at(body, 14),
                });
            }
            b"data" => data = Some(body),
            _ => {}
        }
        // Chunk bodies are padded to an even length.
        pos = body_start.saturating_add(size).saturating_add(size & 1);
    }

    let fmt = fmt.ok_or("missing fmt chunk")?;
    let data = data.ok_or("missing data chunk")?;

    if fmt.format != 1 || fmt.channels != 1 || fmt.bits != 16 {
        return Err(format!(
            "unsupported WAV format: expected 16-bit mono PCM, got format={} channels={} bits={}",
            fmt.format, fmt.channels, fmt.bits
        ));
    }
    if fmt.sample_rate == 0 {
        return Err("sample rate is zero".into());
    }

    // Divide by the same 32767 the encoder multiplies by, so a clip survives
    // an encode/decode round trip bit for bit. A trailing odd byte, which a
    // truncated file can have, is dropped.
    let (pairs, _odd_byte) = data.as_chunks::<2>();
    let samples = pairs
        .iter()
        .map(|c| f32::from(i16::from_le_bytes(*c)) / f32::from(i16::MAX))
        .collect();

    Ok((samples, fmt.sample_rate))
}

fn u16_at(b: &[u8], at: usize) -> u16 {
    u16::from_le_bytes([b[at], b[at + 1]])
}

fn u32_at(b: &[u8], at: usize) -> u32 {
    u32::from_le_bytes([b[at], b[at + 1], b[at + 2], b[at + 3]])
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::encode_wav;

    #[test]
    fn round_trips_the_encoder_output() {
        let input = [0.0, 0.5, -0.5, 1.0, -1.0, 0.25];
        let (out, rate) = parse_wav(&encode_wav(&input, 44_100)).unwrap();
        assert_eq!(rate, 44_100);
        assert_eq!(out.len(), input.len());
        for (a, b) in out.iter().zip(input) {
            assert!((a - b).abs() < 1.0 / 32767.0, "{a} vs {b}");
        }
    }

    #[test]
    fn full_scale_is_exactly_one() {
        let (out, _) = parse_wav(&encode_wav(&[1.0, -1.0], 8_000)).unwrap();
        assert_eq!(out, [1.0, -1.0]);
    }

    #[test]
    fn walks_past_extra_chunks() {
        let wav = encode_wav(&[0.5; 4], 48_000);
        let (head, data_chunk) = wav.split_at(36);
        let mut spliced = head.to_vec();
        spliced.extend_from_slice(b"LIST");
        spliced.extend_from_slice(&4u32.to_le_bytes());
        spliced.extend_from_slice(b"INFO");
        spliced.extend_from_slice(data_chunk);
        let (out, _) = parse_wav(&spliced).unwrap();
        assert_eq!(out.len(), 4);
    }

    #[test]
    fn truncated_data_yields_what_is_present() {
        let wav = encode_wav(&[0.1; 100], 48_000);
        let (out, _) = parse_wav(&wav[..44 + 40]).unwrap();
        assert_eq!(out.len(), 20);
    }

    #[test]
    fn rejects_other_formats_and_garbage() {
        assert_eq!(parse_wav(b"hello").unwrap_err(), "not a RIFF/WAVE file");
        assert_eq!(parse_wav(&[]).unwrap_err(), "not a RIFF/WAVE file");

        // Stereo header: patch the channel count in a valid file.
        let mut stereo = encode_wav(&[0.0; 4], 48_000);
        stereo[22] = 2;
        assert!(parse_wav(&stereo).unwrap_err().contains("channels=2"));

        // Header only, no data chunk.
        let header_only = &encode_wav(&[0.0; 4], 48_000)[..36];
        assert_eq!(parse_wav(header_only).unwrap_err(), "missing data chunk");
    }
}

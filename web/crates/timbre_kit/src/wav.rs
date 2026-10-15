//! Minimal WAV (RIFF) writer: mono, 16-bit signed PCM.
//!
//! The browser hands us `f32` samples from the Web Audio API; this is the one
//! place where they become bytes the API stores and `<audio>` plays back.
//!
//! A WAV file is a 44-byte header followed by raw samples. The header is
//! three chunks: `RIFF` (total size), `fmt ` (how to interpret the samples:
//! PCM, channel count, sample rate, bit depth) and `data` (how many bytes of
//! audio follow). Every integer is little-endian. There is no compression, so
//! writing one is just arithmetic and no dependency is needed.

use wasm_bindgen::prelude::*;

const HEADER_LEN: usize = 44;
const CHANNELS: u16 = 1;
const BITS_PER_SAMPLE: u16 = 16;

/// Encode `samples` (each nominally in -1.0..=1.0) as a 16-bit mono WAV file.
///
/// Web Audio works in `f32` where full scale is ±1.0; WAV stores `i16` where
/// full scale is ±32767, so each sample is scaled by 32767 and rounded.
/// Out-of-range samples are clipped rather than wrapped, so a hot signal
/// distorts instead of exploding into noise.
///
/// The browser calls this once per recording and uploads the returned bytes.
#[wasm_bindgen]
pub fn encode_wav(samples: &[f32], sample_rate: u32) -> Vec<u8> {
    let data_len = samples.len() * 2;
    let mut out = Vec::with_capacity(HEADER_LEN + data_len);

    let block_align = CHANNELS * BITS_PER_SAMPLE / 8;
    let byte_rate = sample_rate * u32::from(block_align);

    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&((HEADER_LEN - 8 + data_len) as u32).to_le_bytes());
    out.extend_from_slice(b"WAVE");

    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // fmt chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // 1 = integer PCM
    out.extend_from_slice(&CHANNELS.to_le_bytes());
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&block_align.to_le_bytes());
    out.extend_from_slice(&BITS_PER_SAMPLE.to_le_bytes());

    out.extend_from_slice(b"data");
    out.extend_from_slice(&(data_len as u32).to_le_bytes());
    out.extend_from_slice(&to_pcm16(samples));

    out
}

/// Just the samples as little-endian 16-bit PCM, no header. This is what a
/// session participant streams to the server, which adds the header after
/// mixing.
#[wasm_bindgen]
pub fn to_pcm16(samples: &[f32]) -> Vec<u8> {
    let mut out = Vec::with_capacity(samples.len() * 2);
    for &s in samples {
        out.extend_from_slice(&to_i16(s).to_le_bytes());
    }
    out
}

fn to_i16(sample: f32) -> i16 {
    (sample.clamp(-1.0, 1.0) * f32::from(i16::MAX)).round() as i16
}

#[cfg(test)]
mod tests {
    use super::*;

    fn u32_at(bytes: &[u8], at: usize) -> u32 {
        u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap())
    }

    fn u16_at(bytes: &[u8], at: usize) -> u16 {
        u16::from_le_bytes(bytes[at..at + 2].try_into().unwrap())
    }

    #[test]
    fn header_describes_mono_16bit_pcm() {
        let wav = encode_wav(&[0.0; 100], 48_000);

        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(&wav[12..16], b"fmt ");
        assert_eq!(u16_at(&wav, 20), 1, "PCM format tag");
        assert_eq!(u16_at(&wav, 22), 1, "channels");
        assert_eq!(u32_at(&wav, 24), 48_000, "sample rate");
        assert_eq!(u32_at(&wav, 28), 96_000, "byte rate");
        assert_eq!(u16_at(&wav, 32), 2, "block align");
        assert_eq!(u16_at(&wav, 34), 16, "bits per sample");
        assert_eq!(&wav[36..40], b"data");
    }

    #[test]
    fn sizes_match_sample_count() {
        let wav = encode_wav(&[0.0; 100], 48_000);

        assert_eq!(wav.len(), 44 + 200);
        assert_eq!(u32_at(&wav, 4), (wav.len() - 8) as u32, "RIFF size");
        assert_eq!(u32_at(&wav, 40), 200, "data size");
    }

    #[test]
    fn samples_scale_to_i16_and_clip() {
        let wav = encode_wav(&[0.0, 1.0, -1.0, 0.5, 2.0, -2.0], 8_000);
        let pcm: Vec<i16> = wav[44..]
            .chunks(2)
            .map(|c| i16::from_le_bytes([c[0], c[1]]))
            .collect();

        assert_eq!(pcm, [0, 32767, -32767, 16384, 32767, -32767]);
    }

    #[test]
    fn pcm16_is_the_wav_body_without_the_header() {
        let samples = [0.0, 0.5, -1.0];
        assert_eq!(to_pcm16(&samples), encode_wav(&samples, 8_000)[44..]);
    }

    #[test]
    fn empty_input_is_a_valid_empty_file() {
        let wav = encode_wav(&[], 44_100);
        assert_eq!(wav.len(), 44);
        assert_eq!(u32_at(&wav, 40), 0);
    }
}

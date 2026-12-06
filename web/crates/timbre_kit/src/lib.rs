//! timbre_kit: the audio code, written once and built twice.
//!
//! Compiled to WebAssembly, the browser hands it raw PCM samples and gets
//! samples back. Compiled natively as the `timbre-fx` binary, the server
//! runs the same effects on a stored recording. Every effect is a pure
//! function over samples, so both builds share the code and the tests.

mod biquad;
mod chain;
mod echo;
mod normalize;
mod wav;
mod wav_decode;

use wasm_bindgen::prelude::*;

pub use biquad::{highpass, lowpass};
pub use chain::{process_wav, Chain, Echo, Filter};
pub use echo::echo;
pub use normalize::normalize;
pub use wav::{encode_wav, to_pcm16};
pub use wav_decode::{decode_wav, parse_wav, DecodedWav};

/// Root-mean-square level of a block of `f32` PCM samples (each in -1.0..=1.0).
///
/// Takes a `Float32Array` straight from the Web Audio API and returns a single
/// scalar the UI can render as a meter.
#[wasm_bindgen]
pub fn rms_level(samples: &[f32]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum_sq: f32 = samples.iter().map(|s| s * s).sum();
    (sum_sq / samples.len() as f32).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rms_of_silence_is_zero() {
        assert_eq!(rms_level(&[0.0; 128]), 0.0);
    }

    #[test]
    fn rms_of_empty_is_zero() {
        assert_eq!(rms_level(&[]), 0.0);
    }

    #[test]
    fn rms_of_full_scale_is_one() {
        assert!((rms_level(&[1.0, -1.0, 1.0, -1.0]) - 1.0).abs() < 1e-6);
    }
}

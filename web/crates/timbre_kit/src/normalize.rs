//! Peak normalisation: scale the whole clip so its loudest sample hits a
//! target level. Quiet phone-mic recordings become usable without clipping.
//!
//! This is the simplest kind of normalisation. It looks at the single loudest
//! sample, not perceived loudness (LUFS), so two clips normalised to the same
//! peak can still sound different in volume. In exchange it is one pass, has
//! no parameters to tune, and can never clip because the peak lands exactly
//! on the target.

use wasm_bindgen::prelude::*;

/// Scale `samples` so the largest absolute value equals `target_peak`
/// (0.0..=1.0). A single gain factor is applied to every sample, so the
/// waveform shape and the ratios between samples are preserved; only the
/// overall level changes. Silence is returned unchanged rather than dividing
/// by zero.
#[wasm_bindgen]
pub fn normalize(samples: &[f32], target_peak: f32) -> Vec<f32> {
    let target = target_peak.clamp(0.0, 1.0);
    let peak = samples.iter().fold(0.0_f32, |acc, s| acc.max(s.abs()));
    if peak == 0.0 {
        return samples.to_vec();
    }
    let gain = target / peak;
    samples.iter().map(|s| s * gain).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn peak(v: &[f32]) -> f32 {
        v.iter().fold(0.0_f32, |acc, s| acc.max(s.abs()))
    }

    #[test]
    fn quiet_signal_is_raised_to_target() {
        let out = normalize(&[0.1, -0.2, 0.05], 1.0);
        assert!((peak(&out) - 1.0).abs() < 1e-6);
        // Relative shape is preserved: ratios between samples do not change.
        assert!((out[0] / out[1] - (0.1 / -0.2)).abs() < 1e-6);
    }

    #[test]
    fn loud_signal_is_lowered_to_target() {
        let out = normalize(&[0.9, -0.9], 0.5);
        assert!((peak(&out) - 0.5).abs() < 1e-6);
    }

    #[test]
    fn silence_stays_silent() {
        assert_eq!(normalize(&[0.0; 16], 1.0), vec![0.0; 16]);
    }

    #[test]
    fn empty_input_is_empty_output() {
        assert!(normalize(&[], 1.0).is_empty());
    }
}

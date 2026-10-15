//! Second-order IIR filters from the RBJ Audio EQ Cookbook, transposed
//! direct form II. One struct, two coefficient recipes (low-pass, high-pass).
//!
//! A biquad is the workhorse of audio equalisation. Each output sample is a
//! weighted sum of the current input, the two previous inputs (the `b`
//! coefficients) and the two previous outputs (the `a` coefficients). Feeding
//! outputs back is what makes it an IIR filter and lets five numbers describe
//! a steep frequency response. The RBJ cookbook gives the standard formulas
//! for turning "cut at 1 kHz" into those five numbers, so the design here is
//! the reference one rather than something invented.
//!
//! Q is fixed at 1/sqrt(2). That is the Butterworth value: the response is
//! flat in the pass band with no resonant bump near the cutoff, and the
//! cutoff frequency itself comes out exactly 3 dB down, which the tests check.

use wasm_bindgen::prelude::*;

/// Butterworth-flat response for a single second-order section.
const DEFAULT_Q: f32 = std::f32::consts::FRAC_1_SQRT_2;

struct Biquad {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: f32,
    z2: f32,
}

impl Biquad {
    fn lowpass(sample_rate: u32, cutoff_hz: f32) -> Self {
        let (cos_w0, alpha) = Self::cookbook_terms(sample_rate, cutoff_hz);
        let a0 = 1.0 + alpha;
        Self::new(
            ((1.0 - cos_w0) / 2.0) / a0,
            (1.0 - cos_w0) / a0,
            ((1.0 - cos_w0) / 2.0) / a0,
            (-2.0 * cos_w0) / a0,
            (1.0 - alpha) / a0,
        )
    }

    fn highpass(sample_rate: u32, cutoff_hz: f32) -> Self {
        let (cos_w0, alpha) = Self::cookbook_terms(sample_rate, cutoff_hz);
        let a0 = 1.0 + alpha;
        Self::new(
            ((1.0 + cos_w0) / 2.0) / a0,
            -(1.0 + cos_w0) / a0,
            ((1.0 + cos_w0) / 2.0) / a0,
            (-2.0 * cos_w0) / a0,
            (1.0 - alpha) / a0,
        )
    }

    /// The two intermediates every cookbook recipe starts from: cos(w0) and
    /// alpha = sin(w0) / 2Q. The cutoff is clamped just under Nyquist, where
    /// the formulas stop being meaningful.
    fn cookbook_terms(sample_rate: u32, cutoff_hz: f32) -> (f32, f32) {
        let nyquist = sample_rate as f32 / 2.0;
        let fc = cutoff_hz.clamp(1.0, nyquist * 0.99);
        let w0 = 2.0 * std::f32::consts::PI * fc / sample_rate as f32;
        (w0.cos(), w0.sin() / (2.0 * DEFAULT_Q))
    }

    fn new(b0: f32, b1: f32, b2: f32, a1: f32, a2: f32) -> Self {
        Self {
            b0,
            b1,
            b2,
            a1,
            a2,
            z1: 0.0,
            z2: 0.0,
        }
    }

    // Transposed direct form II rather than direct form I: the two state
    // values stay on the scale of the output, which behaves better in f32
    // than carrying raw past inputs and outputs separately.
    fn process(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }

    fn run(mut self, samples: &[f32]) -> Vec<f32> {
        samples.iter().map(|&x| self.process(x)).collect()
    }
}

/// Attenuate content above `cutoff_hz`. Tames hiss and sibilance. Each octave
/// above the cutoff is roughly another 12 dB quieter (second-order slope).
#[wasm_bindgen]
pub fn lowpass(samples: &[f32], sample_rate: u32, cutoff_hz: f32) -> Vec<f32> {
    Biquad::lowpass(sample_rate, cutoff_hz).run(samples)
}

/// Attenuate content below `cutoff_hz`. Removes rumble, hum and DC offset,
/// which is a constant offset some microphones add to every sample. Same
/// 12 dB per octave slope as the low-pass, mirrored.
#[wasm_bindgen]
pub fn highpass(samples: &[f32], sample_rate: u32, cutoff_hz: f32) -> Vec<f32> {
    Biquad::highpass(sample_rate, cutoff_hz).run(samples)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: u32 = 48_000;

    fn sine(freq_hz: f32, n: usize) -> Vec<f32> {
        (0..n)
            .map(|i| (2.0 * std::f32::consts::PI * freq_hz * i as f32 / SR as f32).sin())
            .collect()
    }

    /// RMS of the second half, after the filter has settled.
    fn settled_rms(v: &[f32]) -> f32 {
        let tail = &v[v.len() / 2..];
        (tail.iter().map(|s| s * s).sum::<f32>() / tail.len() as f32).sqrt()
    }

    const SINE_RMS: f32 = std::f32::consts::FRAC_1_SQRT_2;

    #[test]
    fn lowpass_keeps_bass_and_cuts_treble() {
        let low = lowpass(&sine(100.0, SR as usize), SR, 1_000.0);
        let high = lowpass(&sine(10_000.0, SR as usize), SR, 1_000.0);

        assert!(settled_rms(&low) > SINE_RMS * 0.95, "100 Hz passes");
        assert!(settled_rms(&high) < SINE_RMS * 0.05, "10 kHz is cut");
    }

    #[test]
    fn highpass_keeps_treble_and_cuts_bass() {
        let low = highpass(&sine(100.0, SR as usize), SR, 1_000.0);
        let high = highpass(&sine(10_000.0, SR as usize), SR, 1_000.0);

        assert!(settled_rms(&low) < SINE_RMS * 0.05, "100 Hz is cut");
        assert!(settled_rms(&high) > SINE_RMS * 0.95, "10 kHz passes");
    }

    #[test]
    fn cutoff_frequency_is_minus_three_db() {
        // Butterworth: a sine at the cutoff comes out at 1/sqrt(2) amplitude.
        let out = lowpass(&sine(1_000.0, SR as usize), SR, 1_000.0);
        let ratio = settled_rms(&out) / SINE_RMS;
        assert!(
            (ratio - std::f32::consts::FRAC_1_SQRT_2).abs() < 0.02,
            "{ratio}"
        );
    }

    #[test]
    fn highpass_removes_dc_offset() {
        let out = highpass(&[0.5; SR as usize], SR, 20.0);
        assert!(settled_rms(&out) < 1e-3);
    }

    #[test]
    fn filters_are_stable_at_extreme_cutoffs() {
        let input = sine(440.0, 4_800);
        for cutoff in [0.0, 1.0, 24_000.0, 1.0e9] {
            assert!(lowpass(&input, SR, cutoff).iter().all(|s| s.is_finite()));
            assert!(highpass(&input, SR, cutoff).iter().all(|s| s.is_finite()));
        }
    }
}

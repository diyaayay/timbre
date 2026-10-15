//! Feedback delay ("echo"). A delay line of `delay_ms` is fed back into itself
//! scaled by `feedback`, and the wet signal is blended with the dry input.
//!
//! A delay line is a ring buffer one delay long. Reading from it gives the
//! signal as it was one delay ago. Writing the input *plus* a scaled copy of
//! that delayed signal back into it is what produces repeats: each lap around
//! the buffer the repeat comes back quieter by the feedback factor. "Dry" is
//! the untouched input, "wet" is the delayed signal, and `mix` is the blend.

use wasm_bindgen::prelude::*;

/// Apply an echo to `samples`.
///
/// * `delay_ms`  gap between repeats; clamped to at least one sample and at
///   most the clip length, so a silly value cannot allocate a huge buffer.
/// * `feedback`  how much of each repeat feeds the next (0.0..=0.95). Capped
///   below 1.0 so the loop always decays instead of running away.
/// * `mix`       wet/dry balance (0.0 dry only, 1.0 wet only).
///
/// Output length equals input length; the tail is cut, which is fine for
/// recordings that end in silence and keeps before/after playback aligned.
#[wasm_bindgen]
pub fn echo(samples: &[f32], sample_rate: u32, delay_ms: f32, feedback: f32, mix: f32) -> Vec<f32> {
    let delay = ((delay_ms.max(0.0) / 1000.0) * sample_rate as f32).round() as usize;
    let delay = delay.clamp(1, samples.len().max(1));
    let feedback = feedback.clamp(0.0, 0.95);
    let mix = mix.clamp(0.0, 1.0);

    // Circular buffer holding the last `delay` samples of the wet signal.
    let mut line = vec![0.0_f32; delay];
    let mut pos = 0;

    samples
        .iter()
        .map(|&dry| {
            let delayed = line[pos];
            // What goes back into the line: the input plus a decayed copy of
            // what came out, which is what makes the repeats repeat.
            line[pos] = dry + delayed * feedback;
            pos = (pos + 1) % delay;
            dry * (1.0 - mix) + delayed * mix
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 1 kHz sample rate so 10 ms is exactly 10 samples.
    const SR: u32 = 1_000;

    #[test]
    fn impulse_repeats_at_the_delay_with_decaying_level() {
        let mut input = vec![0.0; 40];
        input[0] = 1.0;

        let out = echo(&input, SR, 10.0, 0.5, 1.0);

        assert_eq!(out[0], 0.0, "fully wet: nothing at t=0");
        assert!((out[10] - 1.0).abs() < 1e-6, "first repeat");
        assert!((out[20] - 0.5).abs() < 1e-6, "second repeat at half");
        assert!((out[30] - 0.25).abs() < 1e-6, "third repeat at a quarter");
        assert_eq!(out[5], 0.0, "silence between repeats");
    }

    #[test]
    fn dry_mix_returns_the_input() {
        let input: Vec<f32> = (0..20).map(|i| i as f32 / 20.0).collect();
        assert_eq!(echo(&input, SR, 5.0, 0.5, 0.0), input);
    }

    #[test]
    fn output_length_matches_input() {
        assert_eq!(echo(&[0.3; 123], 48_000, 250.0, 0.4, 0.5).len(), 123);
    }

    #[test]
    fn delay_longer_than_the_clip_is_bounded() {
        // One hour of delay on a 20-sample clip must not allocate an hour of
        // buffer; it degrades to "no audible echo" and returns promptly.
        let input = vec![0.5; 20];
        let out = echo(&input, 48_000, 3_600_000.0, 0.5, 1.0);
        assert_eq!(out.len(), 20);
        assert!(
            out.iter().all(|s| *s == 0.0),
            "nothing wraps around in time"
        );
    }

    #[test]
    fn feedback_is_capped_so_the_loop_decays() {
        let mut input = vec![0.0; 2_000];
        input[0] = 1.0;
        let out = echo(&input, SR, 10.0, 5.0, 1.0);
        assert!(out.iter().all(|s| s.abs() <= 1.0));
        assert!(out[1_990] < out[10], "later repeats are quieter");
    }
}

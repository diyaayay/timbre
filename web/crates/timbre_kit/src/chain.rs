//! The effect chain as one value: which stages are on and their settings.
//!
//! The browser calls the effects one by one from JavaScript. Outside the
//! browser there is no such caller, so the order lives here: filter first so
//! rumble or hiss is removed before it gets echoed, echo second, normalize
//! last so the output peak is what was asked for whatever the other two did
//! to the level.

use crate::{echo, encode_wav, highpass, lowpass, normalize, parse_wav};

/// The filter stage holds one filter or none.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Filter {
    HighPass { cutoff_hz: f32 },
    LowPass { cutoff_hz: f32 },
}

/// The echo stage's settings, as `echo` takes them.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Echo {
    pub delay_ms: f32,
    pub feedback: f32,
    pub mix: f32,
}

/// Up to three stages. A stage that is `None` is skipped.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Chain {
    pub filter: Option<Filter>,
    pub echo: Option<Echo>,
    pub normalize: Option<f32>,
}

impl Chain {
    /// Whether no stage is on, which makes `apply` a copy.
    pub fn is_empty(&self) -> bool {
        self.filter.is_none() && self.echo.is_none() && self.normalize.is_none()
    }

    /// Run the stages that are on, in their fixed order.
    pub fn apply(&self, samples: &[f32], sample_rate: u32) -> Vec<f32> {
        let mut out = match self.filter {
            Some(Filter::HighPass { cutoff_hz }) => highpass(samples, sample_rate, cutoff_hz),
            Some(Filter::LowPass { cutoff_hz }) => lowpass(samples, sample_rate, cutoff_hz),
            None => samples.to_vec(),
        };
        if let Some(e) = self.echo {
            out = echo(&out, sample_rate, e.delay_ms, e.feedback, e.mix);
        }
        if let Some(target_peak) = self.normalize {
            out = normalize(&out, target_peak);
        }
        out
    }
}

/// Decode a WAV file, run the chain over it and encode the result at the
/// same sample rate. Fails only if the bytes are not a 16-bit mono PCM WAV.
pub fn process_wav(bytes: &[u8], chain: &Chain) -> Result<Vec<u8>, String> {
    let (samples, sample_rate) = parse_wav(bytes)?;
    Ok(encode_wav(&chain.apply(&samples, sample_rate), sample_rate))
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: u32 = 48_000;

    fn sine(hz: f32, seconds: f32) -> Vec<f32> {
        (0..(RATE as f32 * seconds) as usize)
            .map(|n| 0.5 * (2.0 * std::f32::consts::PI * hz * n as f32 / RATE as f32).sin())
            .collect()
    }

    fn peak(samples: &[f32]) -> f32 {
        samples.iter().fold(0.0, |acc, s| acc.max(s.abs()))
    }

    #[test]
    fn an_empty_chain_changes_nothing() {
        let input = sine(440.0, 0.1);
        assert!(Chain::default().is_empty());
        assert_eq!(Chain::default().apply(&input, RATE), input);
    }

    #[test]
    fn each_stage_matches_the_effect_called_directly() {
        let input = sine(440.0, 0.1);

        let filter = Chain {
            filter: Some(Filter::LowPass { cutoff_hz: 2_000.0 }),
            ..Chain::default()
        };
        assert_eq!(filter.apply(&input, RATE), lowpass(&input, RATE, 2_000.0));

        let echoed = Chain {
            echo: Some(Echo {
                delay_ms: 20.0,
                feedback: 0.3,
                mix: 0.4,
            }),
            ..Chain::default()
        };
        assert_eq!(
            echoed.apply(&input, RATE),
            echo(&input, RATE, 20.0, 0.3, 0.4)
        );

        let level = Chain {
            normalize: Some(0.9),
            ..Chain::default()
        };
        assert_eq!(level.apply(&input, RATE), normalize(&input, 0.9));
    }

    #[test]
    fn stages_run_filter_then_echo_then_normalize() {
        let input = sine(100.0, 0.2);
        let chain = Chain {
            filter: Some(Filter::HighPass { cutoff_hz: 1_000.0 }),
            echo: Some(Echo {
                delay_ms: 30.0,
                feedback: 0.5,
                mix: 0.5,
            }),
            normalize: Some(0.8),
        };

        let by_hand = normalize(
            &echo(&highpass(&input, RATE, 1_000.0), RATE, 30.0, 0.5, 0.5),
            0.8,
        );
        let out = chain.apply(&input, RATE);

        assert_eq!(out, by_hand);
        // Normalize ran last: the peak is the target whatever came before.
        assert!((peak(&out) - 0.8).abs() < 1e-4);
    }

    #[test]
    fn processes_a_wav_file_and_keeps_its_rate_and_length() {
        let input = sine(440.0, 0.1);
        let chain = Chain {
            normalize: Some(1.0),
            ..Chain::default()
        };

        let wav = process_wav(&encode_wav(&input, 44_100), &chain).unwrap();
        let (out, rate) = parse_wav(&wav).unwrap();

        assert_eq!(rate, 44_100);
        assert_eq!(out.len(), input.len());
        assert!((peak(&out) - 1.0).abs() < 1e-3);
    }

    #[test]
    fn refuses_bytes_that_are_not_a_wav() {
        assert_eq!(
            process_wav(b"not audio", &Chain::default()).unwrap_err(),
            "not a RIFF/WAVE file"
        );
    }
}

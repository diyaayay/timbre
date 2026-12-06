//! `timbre-fx`: the effects as a command, for the server.
//!
//!     timbre-fx IN.wav OUT.wav [--high-pass HZ | --low-pass HZ]
//!                              [--echo DELAY_MS,FEEDBACK,MIX]
//!                              [--normalize PEAK]
//!
//! Reads a 16-bit mono PCM WAV, runs the chosen effects in the crate's fixed
//! order whatever order the flags came in, and writes a WAV at the same
//! sample rate. Exits 0 on success, 2 for a bad command line and 1 when the
//! input cannot be read or decoded or the output cannot be written; the
//! reason goes to stderr.

use std::process::ExitCode;

use timbre_kit::{process_wav, Chain, Echo, Filter};

const USAGE: &str = "usage: timbre-fx IN.wav OUT.wav [--high-pass HZ | --low-pass HZ] \
                     [--echo DELAY_MS,FEEDBACK,MIX] [--normalize PEAK]";

#[derive(Debug, PartialEq)]
struct Job {
    input: String,
    output: String,
    chain: Chain,
}

fn main() -> ExitCode {
    let job = match parse_args(std::env::args().skip(1)) {
        Ok(job) => job,
        Err(reason) => {
            eprintln!("timbre-fx: {reason}\n{USAGE}");
            return ExitCode::from(2);
        }
    };

    match run(&job) {
        Ok(()) => ExitCode::SUCCESS,
        Err(reason) => {
            eprintln!("timbre-fx: {reason}");
            ExitCode::FAILURE
        }
    }
}

fn run(job: &Job) -> Result<(), String> {
    let bytes = std::fs::read(&job.input).map_err(|e| format!("cannot read {}: {e}", job.input))?;
    let processed = process_wav(&bytes, &job.chain)?;
    std::fs::write(&job.output, processed).map_err(|e| format!("cannot write {}: {e}", job.output))
}

fn parse_args(args: impl Iterator<Item = String>) -> Result<Job, String> {
    let mut paths = Vec::new();
    let mut chain = Chain::default();
    let mut args = args;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--high-pass" | "--low-pass" => {
                if chain.filter.is_some() {
                    return Err("only one of --high-pass and --low-pass can be used".into());
                }
                let cutoff_hz = number(&arg, args.next())?;
                chain.filter = Some(if arg == "--high-pass" {
                    Filter::HighPass { cutoff_hz }
                } else {
                    Filter::LowPass { cutoff_hz }
                });
            }
            "--echo" => {
                let value = args.next().ok_or("--echo needs DELAY_MS,FEEDBACK,MIX")?;
                let parts: Vec<&str> = value.split(',').collect();
                let [delay_ms, feedback, mix] = parts[..] else {
                    return Err(format!("--echo needs DELAY_MS,FEEDBACK,MIX, got {value}"));
                };
                chain.echo = Some(Echo {
                    delay_ms: number("--echo", Some(delay_ms.into()))?,
                    feedback: number("--echo", Some(feedback.into()))?,
                    mix: number("--echo", Some(mix.into()))?,
                });
            }
            "--normalize" => chain.normalize = Some(number(&arg, args.next())?),
            flag if flag.starts_with("--") => return Err(format!("unknown option {flag}")),
            _ => paths.push(arg),
        }
    }

    match <[String; 2]>::try_from(paths) {
        Ok([input, output]) => Ok(Job {
            input,
            output,
            chain,
        }),
        Err(_) => Err("expected an input path and an output path".into()),
    }
}

/// A finite number for `flag`. NaN and infinity parse as floats but would
/// turn every sample into NaN, so they are refused here.
fn number(flag: &str, value: Option<String>) -> Result<f32, String> {
    let value = value.ok_or_else(|| format!("{flag} needs a number"))?;
    match value.trim().parse::<f32>() {
        Ok(n) if n.is_finite() => Ok(n),
        _ => Err(format!("{flag} needs a number, got {value}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(args: &[&str]) -> Result<Job, String> {
        parse_args(args.iter().map(|s| s.to_string()))
    }

    #[test]
    fn two_paths_and_no_options_is_an_empty_chain() {
        let job = parse(&["in.wav", "out.wav"]).unwrap();
        assert_eq!(job.input, "in.wav");
        assert_eq!(job.output, "out.wav");
        assert!(job.chain.is_empty());
    }

    #[test]
    fn reads_every_option_in_any_order() {
        let job = parse(&[
            "--normalize",
            "0.9",
            "in.wav",
            "--echo",
            "250,0.3,0.25",
            "out.wav",
            "--low-pass",
            "7000",
        ])
        .unwrap();

        assert_eq!(
            job.chain,
            Chain {
                filter: Some(Filter::LowPass { cutoff_hz: 7000.0 }),
                echo: Some(Echo {
                    delay_ms: 250.0,
                    feedback: 0.3,
                    mix: 0.25
                }),
                normalize: Some(0.9),
            }
        );
        assert_eq!(
            (job.input.as_str(), job.output.as_str()),
            ("in.wav", "out.wav")
        );
    }

    #[test]
    fn reads_a_high_pass() {
        let job = parse(&["in.wav", "out.wav", "--high-pass", "100"]).unwrap();
        assert_eq!(
            job.chain.filter,
            Some(Filter::HighPass { cutoff_hz: 100.0 })
        );
    }

    #[test]
    fn refuses_two_filters() {
        let err = parse(&["a", "b", "--high-pass", "100", "--low-pass", "8000"]).unwrap_err();
        assert_eq!(err, "only one of --high-pass and --low-pass can be used");
    }

    #[test]
    fn refuses_values_that_are_missing_or_not_finite_numbers() {
        assert_eq!(
            parse(&["a", "b", "--normalize"]).unwrap_err(),
            "--normalize needs a number"
        );
        assert_eq!(
            parse(&["a", "b", "--low-pass", "loud"]).unwrap_err(),
            "--low-pass needs a number, got loud"
        );
        assert_eq!(
            parse(&["a", "b", "--normalize", "NaN"]).unwrap_err(),
            "--normalize needs a number, got NaN"
        );
        assert_eq!(
            parse(&["a", "b", "--low-pass", "inf"]).unwrap_err(),
            "--low-pass needs a number, got inf"
        );
    }

    #[test]
    fn refuses_an_echo_without_three_numbers() {
        assert_eq!(
            parse(&["a", "b", "--echo", "250,0.3"]).unwrap_err(),
            "--echo needs DELAY_MS,FEEDBACK,MIX, got 250,0.3"
        );
        assert_eq!(
            parse(&["a", "b", "--echo", "250,x,0.3"]).unwrap_err(),
            "--echo needs a number, got x"
        );
        assert_eq!(
            parse(&["a", "b", "--echo"]).unwrap_err(),
            "--echo needs DELAY_MS,FEEDBACK,MIX"
        );
    }

    #[test]
    fn refuses_unknown_options_and_the_wrong_number_of_paths() {
        assert_eq!(
            parse(&["a", "b", "--reverb", "1"]).unwrap_err(),
            "unknown option --reverb"
        );

        for paths in [&[][..], &["a"][..], &["a", "b", "c"][..]] {
            assert_eq!(
                parse(paths).unwrap_err(),
                "expected an input path and an output path"
            );
        }
    }

    #[test]
    fn processes_a_file_on_disk() {
        let dir = std::env::temp_dir().join(format!("timbre-fx-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let input = dir.join("in.wav");
        let output = dir.join("out.wav");

        let quiet: Vec<f32> = (0..4_800).map(|n| 0.1 * (n as f32 * 0.05).sin()).collect();
        std::fs::write(&input, timbre_kit::encode_wav(&quiet, 48_000)).unwrap();

        let job = parse(&[
            input.to_str().unwrap(),
            output.to_str().unwrap(),
            "--normalize",
            "0.9",
        ])
        .unwrap();
        run(&job).unwrap();

        let (samples, rate) = timbre_kit::parse_wav(&std::fs::read(&output).unwrap()).unwrap();
        let peak = samples.iter().fold(0.0_f32, |acc, s| acc.max(s.abs()));
        assert_eq!(rate, 48_000);
        assert_eq!(samples.len(), quiet.len());
        assert!((peak - 0.9).abs() < 1e-3, "peak was {peak}");

        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn reports_a_missing_input_and_a_file_that_is_not_a_wav() {
        let missing = parse(&["/nonexistent/in.wav", "/tmp/out.wav"]).unwrap();
        assert!(run(&missing)
            .unwrap_err()
            .starts_with("cannot read /nonexistent/in.wav"));

        let dir = std::env::temp_dir().join(format!("timbre-fx-bad-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let input = dir.join("in.wav");
        std::fs::write(&input, b"not audio").unwrap();

        let job = parse(&[
            input.to_str().unwrap(),
            dir.join("out.wav").to_str().unwrap(),
        ])
        .unwrap();
        assert_eq!(run(&job).unwrap_err(), "not a RIFF/WAVE file");

        std::fs::remove_dir_all(&dir).unwrap();
    }
}

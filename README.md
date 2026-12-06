# timbre

[![ci](https://github.com/diyaayay/timbre/actions/workflows/ci.yml/badge.svg)](https://github.com/diyaayay/timbre/actions/workflows/ci.yml)

A voice recorder built on Elixir/Phoenix, React and Rust compiled to
WebAssembly. Record a clip in the browser, save it to SQLite through a
Phoenix JSON API, play it back, and run audio effects on it in the browser
with Rust. Several people can also join a shared session and have their
microphones mixed into one recording on the server.

![A saved recording with its generated title, summary and transcript](demo/transcription.png)

## Contents

- [Demo](#demo)
- [What it does](#what-it-does)
- [Stack](#stack)
- [Design in short](#design-in-short)
- [Running locally](#running-locally)
- [Tests and checks](#tests-and-checks)
- [API](#api)
- [Deploying](#deploying)
- [Out of scope](#out-of-scope)

## Demo

A four minute video is in the repo at
[`demo/timbre-demo.mp4`](demo/timbre-demo.mp4). It shows record and save,
duplicate titles getting a suffix, a session joined from a laptop and a
phone with both people talking, the mix played back, and effects applied to
a plain take and to the session mix. Transcription was added after the
video; the screenshot above shows it.

> [!NOTE]
> The app audio in the video was captured through OBS from Bluetooth
> headphones and glitches slightly.

## What it does

- **Record.** An AudioWorklet captures the microphone as raw PCM at 48 kHz
  mono. A level meter and timer run while recording; the timer counts
  captured audio, not wall-clock time. Stop, hear the take, give it a title,
  save. Mic permission, missing device, device busy and a silent mic each get
  a sentence saying what to do. Unplugging the mic mid-take keeps what was
  captured.
- **Save.** The clip is encoded to 16-bit WAV in Rust and posted as
  multipart. The API parses the WAV header itself, stores the bytes in
  SQLite, and derives sample rate and duration from the bytes rather than
  trusting the form. Titles are unique; duplicates get a numeric suffix and
  untitled takes are numbered.
- **List and play.** Metadata list, newest first, never loading the audio
  column. Each row plays through the browser's own player pointed at the
  audio route.
- **Effects.** Open a saved clip, choose a high-pass or low-pass filter
  (RBJ biquad), an echo (feedback delay), and peak normalisation, press
  Apply, and compare original and processed side by side, with waveforms.
  Save the result as a new recording. All DSP runs in Rust via WASM; the
  original is never modified.
- **Transcribe.** One action on a saved recording sends the audio to Groq's
  Whisper for a transcript, then to an LLM on Groq for a title and a short
  summary, in a background job the page polls. Needs `GROQ_API_KEY`; without
  it the button is hidden and the endpoint answers 503.
- **Sessions.** Start a shared session and send the link. Everyone who joins
  streams their microphone to the server over a Phoenix Channel as 16-bit
  PCM frames; Presence shows who is in the room. Any participant presses
  "Finish and mix": the server lines the streams up by when each person
  started, sums them, saves the result as a recording, and plays it to the
  room. One link is one take; the mixed screen offers a fresh link for the
  next one.

## Stack

| Layer | What | Where |
|---|---|---|
| API | Phoenix 1.8 JSON API, Channels and Presence, Ecto on SQLite | `api/` |
| Web | React, Vite and Tailwind; a client of the API with no server logic | `web/` |
| DSP | Rust compiled to WebAssembly with `wasm-pack` | `web/crates/timbre_kit/` |
| Tooling | Nix flake for the toolchain, `just` for commands, GitHub Actions for CI | `flake.nix`, `justfile`, `.github/` |

## Design in short

One audio format end to end: mono 48 kHz 16-bit PCM in a WAV container.
The browser captures it, Rust encodes and decodes it, Phoenix validates it
by reading the header with binary pattern matching, and every browser plays
it natively. The Rust crate exposes pure functions, samples in and samples
out, so every effect is unit tested natively with `cargo test` and no
browser. The Phoenix side follows the generator conventions: a context owns
the data, a thin controller renders JSON, a fallback controller turns error
tuples into responses.

## Running locally

With Nix and direnv, `direnv allow` gives you the pinned toolchain. Without
Nix you need Elixir 1.18+ with a full Erlang/OTP, Node 22+, Rust with the
`wasm32-unknown-unknown` target, `wasm-pack`, and `just`. On Arch, note that
`pacman -S elixir` installs only `erlang-core`; add `erlang-headless`.

```bash
just setup   # build WASM, npm install, mix setup (creates api/.tmp/timbre_dev.db)
just dev     # Phoenix on :4010 and Vite on :5173
```

Open http://localhost:5173. Both status dots in the header turn blue when
the API and the WASM module are reachable. The microphone needs a secure
context, which localhost is.

## Tests and checks

```bash
just test    # cargo test + mix test
just check   # tsc typecheck + mix format --check-formatted
```

Rust tests cover the WAV encoder and decoder (including an encode/decode
round trip), and each effect against synthetic signals: the echo test places
an impulse and asserts repeats at the expected samples and levels; the filter
test asserts a sine at the cutoff comes out 3 dB down, which checks the
coefficients and not just the direction. Elixir tests cover the WAV header
parser, the recordings context including title uniqueness, and every API
route through the real multipart path.

## API

| Method | Path | What |
|---|---|---|
| `GET` | `/api/recordings` | metadata list, newest first |
| `POST` | `/api/recordings` | multipart: `file` (16-bit mono WAV), optional `title` |
| `GET` | `/api/recordings/:id` | one recording's metadata |
| `GET` | `/api/recordings/:id/audio` | the WAV bytes, served inline |
| `POST` | `/api/recordings/:id/transcribe` | start transcript + summary; 202, or 503 if not configured |
| `DELETE` | `/api/recordings/:id` | remove it |
| `POST` | `/api/sessions` | create a session; returns its slug |
| `GET` | `/api/sessions/:slug` | session status and the mixed recording id |
| `WS` | `/socket`, topic `session:<slug>` | join with a name; binary `chunk` frames; `finish` broadcasts `mixed` |
| `GET` | `/healthz`, `/readyz` | liveness, readiness (pings the database) |

Uploads that are not 16-bit mono PCM WAV are rejected with a 422 and the
reason. The multipart limit is 100 MB, about seventeen minutes of audio.

## Deploying

The `Dockerfile` builds the WASM package, the Vite bundle and a Phoenix
release in three stages and serves everything from one container: Phoenix
serves `index.html` and the fingerprinted assets from `priv/static`. SQLite
lives at `DATABASE_PATH` on a mounted volume, and migrations run at boot.

```bash
docker build -t timbre .
docker run --rm -p 4010:4010 -v timbre_data:/data \
  -e SECRET_KEY_BASE=$(openssl rand -base64 48) -e PHX_HOST=localhost timbre
```

I have run it on Railway, deployed from this directory with the
Railway CLI: `railway init`, `railway up`, a volume mounted at `/data`, and
the variables `SECRET_KEY_BASE`, `DATABASE_PATH=/data/timbre.db`,
`PHX_SERVER=true`, `PHX_HOST=<the generated domain>` and, for transcription,
`GROQ_API_KEY`. Railway supplies `PORT`. `fly.toml` and `render.yaml`
describe the same container for Fly.io and Render; Fly needs a payment
method on file to start a machine, and Render's free tier has no persistent
disk.

## Out of scope

Live monitoring between participants, loudness normalisation, stereo,
authentication and pagination were ruled out of scope from the start.

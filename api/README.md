# timbre API

The Phoenix side of timbre. Everything about running, testing and deploying
the whole project is in the [root README](../README.md); this directory is
driven through the `just` recipes there.

Layout worth knowing:

- `lib/timbre/recordings/` — the recordings context, schema, and the WAV
  header parser and writer.
- `lib/timbre/sessions/` — shared sessions: context, the pure mixer, and the
  per-session GenServer.
- `lib/timbre_web/controllers/` — JSON controllers and views.
- `lib/timbre_web/channels/` — the socket and the session channel.
- `lib/timbre/release.ex`, `rel/overlays/bin/` — what the production release
  runs at boot.

`mix precommit` is the gate: compile with warnings as errors, format, test.

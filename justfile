# timbre. Phoenix API + React/Vite web + Rust→WASM.
# `just setup` once, then `just dev`. Run `just --list` to see everything.

set shell := ["bash", "-Eeuo", "pipefail", "-c"]

# Default recipe shows available commands
default:
    @just --list --unsorted

# --- setup -----------------------------------------------------------------

# One-shot: build the WASM package, install web deps, set up the API + database.
setup: build-wasm build-fx
    cd web && npm install
    cd api && mix setup

# --- database (SQLite, api/.tmp/) ------------------------------------------

# Create the database and run migrations.
db-setup:
    cd api && mix ecto.setup

# Run pending migrations.
db-migrate:
    cd api && mix ecto.migrate

# New migration: `just db-gen-migration create_recordings`.
db-gen-migration name:
    cd api && mix ecto.gen.migration {{name}}

# Drop and recreate the database from scratch.
db-reset:
    cd api && mix ecto.reset

# --- dev -------------------------------------------------------------------

# Run API (:4010) and web (:5173) together. Ctrl-C stops both.
dev:
    #!/usr/bin/env bash
    set -Eeuo pipefail
    (cd api && mix phx.server) &
    api_pid=$!
    trap 'kill $api_pid 2>/dev/null || true' EXIT
    cd web && npm run dev

# Phoenix API only, on http://localhost:4010 (IEx-attached).
api:
    cd api && iex -S mix phx.server

# Web dev server only, on http://localhost:5173 (proxies /api -> :4010).
web:
    cd web && npm run dev

# --- build -----------------------------------------------------------------

# Compile the Rust crate to WASM (web/crates/timbre_kit/pkg).
build-wasm:
    cd web && npm run build:wasm

# Build timbre-fx, the native effects command the API runs.
build-fx:
    cd web/crates/timbre_kit && cargo build --release --bin timbre-fx

# Production build of everything.
build: build-wasm
    cd web && npm run build
    cd api && MIX_ENV=prod mix compile

# --- quality ---------------------------------------------------------------

# Run the Rust + Elixir test suites.
# Force MIX_ENV=test — the nix shell exports MIX_ENV=dev, which would otherwise
# override `mix test`'s implicit test env and compile the wrong paths/config.
test: build-fx
    cd web/crates/timbre_kit && cargo test
    cd api && MIX_ENV=test mix test

# Extra arguments pass through: `just eval --only hiss --delay 5`.
# Run the effect-suggestion evals against the real model (needs GROQ_API_KEY).
eval *args:
    cd api && mix timbre.eval {{args}}

# Show logged effect suggestions and their ratings: `just suggestions --rating down`.
suggestions *args:
    cd api && mix timbre.suggestions {{args}}

# The full static gate: Rust fmt + clippy, web typecheck, API format check.
check:
    cd web/crates/timbre_kit && cargo fmt --check && cargo clippy --all-targets -- -D warnings
    cd web && npm run typecheck
    cd api && mix format --check-formatted

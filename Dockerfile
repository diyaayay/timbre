# syntax=docker/dockerfile:1
# Three build stages, one small runtime image. Build from the repo root:
#   docker build -t timbre .
# The stages mirror `just build`: Rust -> WASM and the native effects
# command, Vite bundle, Phoenix release.

ARG ELIXIR_IMAGE=hexpm/elixir:1.18.4-erlang-27.3.4.16-debian-bookworm-20260824-slim
ARG RUNTIME_IMAGE=debian:bookworm-slim

# ---- 1. Rust crate -> WebAssembly package and native command -------------
FROM rust:1-bookworm AS wasm
RUN rustup target add wasm32-unknown-unknown \
 && curl -sSfL https://rustwasm.github.io/wasm-pack/installer/init.sh | sh
WORKDIR /src
COPY web/crates/timbre_kit ./timbre_kit
# wasm-pack fetches the wasm-bindgen CLI matching the version pinned in Cargo.toml.
RUN wasm-pack build timbre_kit --release --target web --out-dir pkg
# The same crate built natively: the command the API runs to apply effects.
RUN cargo build --release --bin timbre-fx --manifest-path timbre_kit/Cargo.toml

# ---- 2. Vite bundle -------------------------------------------------------
FROM node:22-bookworm-slim AS web
WORKDIR /web
COPY web/package.json web/package-lock.json ./
COPY --from=wasm /src/timbre_kit/pkg ./crates/timbre_kit/pkg
RUN npm ci
COPY web/index.html web/vite.config.ts web/tsconfig.json ./
COPY web/src ./src
RUN npx tsc -b && npx vite build

# ---- 3. Phoenix release ---------------------------------------------------
FROM ${ELIXIR_IMAGE} AS build
RUN apt-get update -y && apt-get install -y build-essential git \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
WORKDIR /app
RUN mix local.hex --force && mix local.rebar --force
ENV MIX_ENV=prod
COPY api/mix.exs api/mix.lock ./
RUN mix deps.get --only $MIX_ENV
RUN mkdir config
COPY api/config/config.exs api/config/prod.exs config/
RUN mix deps.compile
COPY api/priv priv
COPY api/lib lib
RUN mix compile
# The web build is served by Phoenix from priv/static (see PageController).
COPY --from=web /web/dist/ priv/static/
COPY api/config/runtime.exs config/
COPY api/rel rel
RUN mix release

# ---- runtime --------------------------------------------------------------
FROM ${RUNTIME_IMAGE}
RUN apt-get update -y \
 && apt-get install -y libstdc++6 openssl libncurses6 locales ca-certificates gosu \
 && apt-get clean && rm -rf /var/lib/apt/lists/* \
 && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8
WORKDIR /app
RUN useradd --create-home app && chown app /app && mkdir -p /data && chown app /data
COPY --from=build --chown=app:app /app/_build/prod/rel/timbre ./
# Built on the same Debian release as this image, so it links against the
# libc that is here.
COPY --from=wasm /src/timbre_kit/target/release/timbre-fx /usr/local/bin/timbre-fx
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
# SQLite lives on a mounted volume; runtime.exs reads DATABASE_PATH.
ENV PHX_SERVER=true DATABASE_PATH=/data/timbre.db PORT=4010
EXPOSE 4010
# The entrypoint starts as root, chowns the volume mount to `app`, and drops
# privileges. bin/server then migrates and starts: migrations run at boot
# because a deploy-time release command would run without the volume.
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["/app/bin/server"]

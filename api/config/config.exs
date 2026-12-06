# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :timbre,
  ecto_repos: [Timbre.Repo],
  generators: [timestamp_type: :utc_datetime]

# Transcription backend. The key is read at runtime (config/runtime.exs).
config :timbre, Timbre.Transcription, provider: Timbre.Transcription.Groq

# The model that turns a described sound into effect settings.
config :timbre, Timbre.Assistant, provider: Timbre.Assistant.Groq

# timbre-fx, the Rust effects built as a native command (`just build-fx`).
# The release image installs it elsewhere; see config/runtime.exs.
config :timbre, Timbre.Effects,
  binary: Path.expand("../../web/crates/timbre_kit/target/release/timbre-fx", __DIR__)

# Limits as {requests, window in ms}. Suggest and transcribe call a model:
# the provider's free tier allows about 1,000 requests a day, a suggestion
# takes two or three of them and a transcription two. Apply costs CPU and
# stores a new recording each time.
config :timbre, Timbre.RateLimit,
  suggest: [per_client: {5, :timer.minutes(1)}, total: {200, :timer.hours(24)}],
  transcribe: [per_client: {3, :timer.minutes(1)}, total: {100, :timer.hours(24)}],
  apply: [per_client: {10, :timer.minutes(1)}, total: {500, :timer.hours(24)}]

# Configure the endpoint
config :timbre, TimbreWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: TimbreWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Timbre.PubSub,
  live_view: [signing_salt: "7LN+ZGho"]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

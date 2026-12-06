defmodule TimbreWeb.Router do
  use TimbreWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  # Ops probes — unauthenticated, no `:accepts` plug so bare LB/k8s probes work.
  scope "/", TimbreWeb do
    get "/healthz", HealthController, :live
    get "/readyz", HealthController, :ready
  end

  # The Model Context Protocol endpoint, for agents rather than browsers.
  # Listed for every method so that a GET is refused here instead of
  # falling through to the page below.
  scope "/", TimbreWeb do
    pipe_through :api

    post "/mcp", MCPController, :handle
    match :*, "/mcp", MCPController, :method_not_allowed
  end

  scope "/api", TimbreWeb do
    pipe_through :api

    resources "/recordings", RecordingController, only: [:index, :show, :create, :delete]
    get "/recordings/:id/audio", RecordingController, :audio
    post "/recordings/:id/transcribe", RecordingController, :transcribe
    post "/recordings/:recording_id/effects/suggest", EffectController, :suggest
    post "/recordings/:recording_id/effects/apply", EffectController, :apply
    get "/suggestions/summary", SuggestionController, :summary
    put "/suggestions/:id/rating", SuggestionController, :rate

    post "/sessions", SessionController, :create
    get "/sessions/:slug", SessionController, :show

    # Unknown API paths are JSON 404s, not the single page app.
    match :*, "/*path", PageController, :api_not_found
  end

  # Everything else is the React app. Must stay last: routes match in order.
  scope "/", TimbreWeb do
    get "/*path", PageController, :index
  end
end

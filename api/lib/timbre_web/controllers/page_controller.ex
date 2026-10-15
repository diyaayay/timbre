defmodule TimbreWeb.PageController do
  @moduledoc """
  The two catch-all routes at the bottom of the router.

  `index` serves the built React app in production. Vite writes `index.html`
  and a fingerprinted `assets/` directory; the Dockerfile copies them into
  `priv/static`. `Plug.Static` serves the assets directly, and every other
  non-API path gets `index.html` so the single page app owns routing.

  `api_not_found` answers unknown `/api/*` paths with JSON rather than HTML.
  """
  use TimbreWeb, :controller

  def api_not_found(conn, _params) do
    conn
    |> put_status(:not_found)
    |> put_view(json: TimbreWeb.ErrorJSON)
    |> render(:"404")
  end

  def index(conn, _params) do
    index = Application.app_dir(:timbre, "priv/static/index.html")

    if File.exists?(index) do
      conn
      |> put_resp_content_type("text/html")
      |> send_file(200, index)
    else
      # Dev: Vite serves the app on :5173 and proxies here; nothing to show.
      send_resp(conn, 404, "No web build in priv/static. In dev, open http://localhost:5173.")
    end
  end
end

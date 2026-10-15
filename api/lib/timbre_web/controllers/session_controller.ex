defmodule TimbreWeb.SessionController do
  use TimbreWeb, :controller

  alias Timbre.Sessions

  action_fallback TimbreWeb.FallbackController

  def create(conn, _params) do
    with {:ok, session} <- Sessions.create_session() do
      conn
      |> put_status(:created)
      |> render(:show, session: session)
    end
  end

  def show(conn, %{"slug" => slug}) do
    render(conn, :show, session: Sessions.get_session_by_slug!(slug))
  end
end

defmodule TimbreWeb.FallbackController do
  @moduledoc """
  Turns the error tuples contexts return into HTTP responses, so controller
  actions can be written as a `with` over the happy path only.
  """
  use TimbreWeb, :controller

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    conn
    |> put_status(:unprocessable_entity)
    |> put_view(json: TimbreWeb.ChangesetJSON)
    |> render(:error, changeset: changeset)
  end

  def call(conn, {:error, :missing_file}) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: %{file: ["is required"]}})
  end
end

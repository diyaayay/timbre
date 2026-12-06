defmodule TimbreWeb.EffectController do
  @moduledoc """
  Effect suggestions for a saved clip. The request carries a plain-language
  `instruction`; the answer is a plan of effect steps for the browser to load
  into its controls. Nothing is processed or saved here.
  """
  use TimbreWeb, :controller

  alias Timbre.Assistant
  alias Timbre.Recordings

  plug TimbreWeb.Plugs.RateLimit, :suggest when action == :suggest

  def suggest(conn, %{"recording_id" => id} = params) do
    if Assistant.available?() do
      recording = Recordings.get_recording!(id)

      case Assistant.suggest_effects(recording, params["instruction"]) do
        {:ok, plan} ->
          json(conn, %{data: plan})

        {:error, {:invalid, message}} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{errors: %{instruction: [message]}})

        # The model call failed, not this server and not the request.
        {:error, {:provider, message}} ->
          conn
          |> put_status(:bad_gateway)
          |> json(%{errors: %{detail: message}})
      end
    else
      conn
      |> put_status(:service_unavailable)
      |> json(%{errors: %{detail: "effect suggestions are not configured on this server"}})
    end
  end
end

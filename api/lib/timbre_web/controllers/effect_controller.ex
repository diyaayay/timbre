defmodule TimbreWeb.EffectController do
  @moduledoc """
  Effect suggestions for a saved clip. The request carries a plain-language
  `instruction`; the answer is a plan of effect steps for the browser to load
  into its controls. No audio is processed here; the run itself is logged
  so it can be rated and reviewed.
  """
  use TimbreWeb, :controller

  alias Timbre.Assistant
  alias Timbre.Recordings
  alias Timbre.Suggestions

  plug TimbreWeb.Plugs.RateLimit, :suggest when action == :suggest

  def suggest(conn, %{"recording_id" => id} = params) do
    if Assistant.available?() do
      recording = Recordings.get_recording!(id)

      {result, usage} = Assistant.run(recording, params["instruction"])
      # No usage means the instruction was rejected before any model call.
      logged = usage && Suggestions.record(recording, params["instruction"], result, usage)

      case result do
        {:ok, plan} ->
          json(conn, %{data: plan |> Map.put(:id, logged && logged.id) |> Map.put(:usage, usage)})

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

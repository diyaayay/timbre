defmodule TimbreWeb.EffectController do
  @moduledoc """
  Effect suggestions for a saved clip. The request carries a plain-language
  `instruction`; the answer is a plan of effect steps for the browser to load
  into its controls, and the run is logged so it can be rated and reviewed.
  A plan, or any list of steps, can also be applied here on the server.
  """
  use TimbreWeb, :controller

  alias Timbre.Assistant
  alias Timbre.Effects
  alias Timbre.Recordings
  alias Timbre.Suggestions

  plug TimbreWeb.Plugs.RateLimit, :suggest when action == :suggest
  plug TimbreWeb.Plugs.RateLimit, :apply when action == :apply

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

  # Run the effects on the server and save the result as a new recording.
  # The browser applies effects itself; this is for clients that cannot.
  def apply(conn, %{"recording_id" => id} = params) do
    if Effects.available?() do
      recording = Recordings.get_recording!(id)

      case Effects.apply_to(recording, params["steps"], title: params["title"]) do
        {:ok, created} ->
          conn
          |> put_status(:created)
          |> put_resp_header("location", ~p"/api/recordings/#{created}")
          |> put_view(json: TimbreWeb.RecordingJSON)
          |> render(:show, recording: created)

        {:error, {:invalid, message}} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{errors: %{detail: message}})

        {:error, {:failed, message}} ->
          conn
          |> put_status(:internal_server_error)
          |> json(%{errors: %{detail: message}})
      end
    else
      conn
      |> put_status(:service_unavailable)
      |> json(%{errors: %{detail: "effects are not available on this server"}})
    end
  end
end

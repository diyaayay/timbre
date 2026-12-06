defmodule TimbreWeb.RecordingController do
  @moduledoc """
  JSON API for saved clips. Uploads arrive as multipart with one `file` field
  and an optional `title`; everything else about the clip is read from the
  bytes by the context. Audio is served from its own route so the list and
  show endpoints stay small.
  """
  use TimbreWeb, :controller

  alias Timbre.Recordings
  alias Timbre.Recordings.Recording

  plug TimbreWeb.Plugs.RateLimit, :transcribe when action == :transcribe

  action_fallback TimbreWeb.FallbackController

  def index(conn, _params) do
    render(conn, :index, recordings: Recordings.list_recordings())
  end

  def create(conn, %{"file" => %Plug.Upload{path: path}} = params) do
    attrs = %{"title" => params["title"], "data" => File.read!(path)}

    with {:ok, %Recording{} = recording} <- Recordings.create_recording(attrs) do
      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/recordings/#{recording}")
      |> render(:show, recording: recording)
    end
  end

  def create(_conn, _params), do: {:error, :missing_file}

  def show(conn, %{"id" => id}) do
    render(conn, :show, recording: Recordings.get_recording!(id))
  end

  # The bytes themselves, playable directly from an `<audio src>`.
  def audio(conn, %{"id" => id}) do
    recording = Recordings.get_recording!(id)

    conn
    |> put_resp_header("cache-control", "private, max-age=31536000, immutable")
    |> send_download({:binary, recording.data},
      filename: "recording-#{recording.id}.wav",
      content_type: recording.mime_type,
      disposition: :inline
    )
  end

  # Kick off transcript + summary in the background; the client polls `show`.
  def transcribe(conn, %{"id" => id}) do
    if Timbre.Transcription.available?() do
      recording = Recordings.get_recording!(id)

      with {:ok, pending} <- Timbre.Transcription.request(recording) do
        conn
        |> put_status(:accepted)
        |> render(:show, recording: pending)
      end
    else
      conn
      |> put_status(:service_unavailable)
      |> json(%{errors: %{detail: "transcription is not configured on this server"}})
    end
  end

  def delete(conn, %{"id" => id}) do
    recording = Recordings.get_recording!(id)

    with {:ok, %Recording{}} <- Recordings.delete_recording(recording) do
      send_resp(conn, :no_content, "")
    end
  end
end

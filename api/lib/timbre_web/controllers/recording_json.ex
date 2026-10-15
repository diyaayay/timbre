defmodule TimbreWeb.RecordingJSON do
  @moduledoc "Renders recording metadata. The audio bytes are never in JSON."

  def index(%{recordings: recordings}) do
    %{data: Enum.map(recordings, &data/1)}
  end

  def show(%{recording: recording}) do
    %{data: data(recording)}
  end

  # Accepts both a `%Recording{}` and the metadata map the list query returns.
  defp data(recording) do
    %{
      id: recording.id,
      title: recording.title,
      mime_type: recording.mime_type,
      sample_rate: recording.sample_rate,
      duration_ms: recording.duration_ms,
      byte_size: recording.byte_size,
      inserted_at: recording.inserted_at,
      transcript: recording.transcript,
      summary: recording.summary,
      ai_title: recording.ai_title,
      transcription_status: recording.transcription_status,
      transcription_error: recording.transcription_error
    }
  end
end

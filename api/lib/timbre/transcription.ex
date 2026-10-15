defmodule Timbre.Transcription do
  @moduledoc """
  Transcript, title and summary for a saved recording.

  `request/1` marks the recording pending and runs the provider in a
  supervised task so the HTTP request returns at once; the client polls the
  recording until the status is `done` or `failed`. `run/1` is the work
  itself, public so tests can call it synchronously with a fake provider.
  """

  import Ecto.Changeset

  alias Timbre.Recordings
  alias Timbre.Recordings.Recording
  alias Timbre.Repo

  @fields [:transcript, :summary, :ai_title, :transcription_status, :transcription_error]

  def provider, do: Application.fetch_env!(:timbre, __MODULE__)[:provider]

  @doc "Whether the configured provider has its credentials."
  def available?, do: provider().configured?()

  @doc """
  Start transcribing in the background. Returns the recording marked pending.
  Idempotent: a recording that is already pending is returned as is, so a
  double click or two tabs cannot start two jobs for one clip.
  """
  def request(%Recording{transcription_status: "pending"} = recording), do: {:ok, recording}

  def request(%Recording{} = recording) do
    with {:ok, pending} <-
           set(recording, transcription_status: "pending", transcription_error: nil) do
      Task.Supervisor.start_child(Timbre.TaskSupervisor, fn -> run_safely(pending.id) end)
      {:ok, pending}
    end
  end

  # A provider that raises instead of returning an error tuple must not leave
  # the row pending forever with the page polling it.
  defp run_safely(recording_id) do
    run(recording_id)
  rescue
    e ->
      recording_id
      |> Recordings.get_recording!()
      |> fail("unexpected error: " <> Exception.message(e))
  end

  @doc "Transcribe and summarise one recording now, storing the outcome."
  def run(recording_id) do
    recording = Recordings.get_recording!(recording_id)

    case provider().transcribe(recording.data) do
      {:error, reason} ->
        fail(recording, reason)

      {:ok, transcript} ->
        # The transcript is worth keeping even if the summary step fails.
        {:ok, recording} = set(recording, transcript: transcript)

        case provider().summarize(transcript) do
          {:ok, %{title: title, summary: summary}} ->
            set(recording,
              summary: summary,
              ai_title: title,
              transcription_status: "done",
              transcription_error: nil
            )

          {:error, reason} ->
            fail(recording, reason)
        end
    end
  end

  defp fail(recording, reason),
    do: set(recording, transcription_status: "failed", transcription_error: to_string(reason))

  defp set(recording, attrs) do
    recording
    |> change(Keyword.take(attrs, @fields))
    |> Repo.update()
  end
end

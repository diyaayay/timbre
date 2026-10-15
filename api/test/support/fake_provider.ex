defmodule Timbre.Transcription.FakeProvider do
  @moduledoc """
  Deterministic stand-in for the transcription provider. Tests choose the
  outcome by the audio's size, so no process state or mocking library is
  needed: an empty data chunk (44-byte file) fails transcription, a transcript
  containing "unsummarisable" fails summarisation, anything else succeeds.
  """
  @behaviour Timbre.Transcription.Provider

  @impl true
  def configured?, do: true

  @impl true
  def transcribe(wav) when byte_size(wav) <= 44, do: {:error, "no audio to transcribe"}
  # 1000 samples = 2044 bytes: the one clip size whose summary step fails.
  def transcribe(wav) when byte_size(wav) == 2044, do: {:ok, "unsummarisable transcript"}
  # 1002 samples = 2048 bytes: the provider blows up instead of returning an error.
  def transcribe(wav) when byte_size(wav) == 2048, do: raise("provider exploded")
  def transcribe(wav), do: {:ok, "fake transcript of #{byte_size(wav)} bytes"}

  @impl true
  def summarize("unsummarisable" <> _), do: {:error, "could not summarise"}

  def summarize(transcript),
    do: {:ok, %{title: "Fake title", summary: "Summary of: #{transcript}"}}
end

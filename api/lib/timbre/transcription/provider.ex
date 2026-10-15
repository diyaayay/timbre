defmodule Timbre.Transcription.Provider do
  @moduledoc """
  What a transcription backend must do. Kept to two calls so the context can
  be tested with a fake and the real provider swapped by config.
  """

  @doc "Whether the provider has what it needs (credentials) to be called."
  @callback configured?() :: boolean()

  @doc "Speech to text for a 16-bit mono WAV binary."
  @callback transcribe(wav :: binary()) :: {:ok, String.t()} | {:error, String.t()}

  @doc "A short title and a summary for a transcript."
  @callback summarize(transcript :: String.t()) ::
              {:ok, %{title: String.t(), summary: String.t()}} | {:error, String.t()}
end

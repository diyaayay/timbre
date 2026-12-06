defmodule Timbre.Assistant.Provider do
  @moduledoc """
  What a model backend must do for the assistant: take a plain-language
  request and answer with tool calls. Kept to one call so the context can be
  tested with a fake and the real provider swapped by config.
  """

  @type call :: %{name: String.t(), arguments: term()}

  @doc "Whether the provider has what it needs (credentials) to be called."
  @callback configured?() :: boolean()

  @doc """
  Ask the model which effects achieve `instruction`. `clip` carries facts
  about the recording the model may use. The calls are returned as the model
  made them, unchecked; `note` is anything it said in plain text.
  """
  @callback suggest_effects(instruction :: String.t(), clip :: map()) ::
              {:ok, %{calls: [call()], note: String.t() | nil}} | {:error, String.t()}
end

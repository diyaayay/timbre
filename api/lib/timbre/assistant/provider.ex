defmodule Timbre.Assistant.Provider do
  @moduledoc """
  What a model backend must do for the assistant: given the conversation so
  far, produce the next turn. Kept to one call so the loop in
  `Timbre.Assistant` can be tested with a fake and the real provider swapped
  by config.
  """

  @type call :: %{id: String.t(), name: String.t(), arguments: term()}
  @type usage :: %{prompt_tokens: non_neg_integer(), completion_tokens: non_neg_integer()}

  @doc "Whether the provider has what it needs (credentials) to be called."
  @callback configured?() :: boolean()

  @doc "The model's name, kept with each logged run."
  @callback model() :: String.t()

  @doc """
  The model's next turn for `messages`, which are in the OpenAI chat format.
  The calls are returned as the model made them, unchecked; `note` is
  anything it said in plain text. A turn with no calls ends the conversation.
  `usage` is the token count for this turn, if the provider reports one.
  """
  @callback next_turn(messages :: [map()]) ::
              {:ok, %{:calls => [call()], :note => String.t() | nil, optional(:usage) => usage()}}
              | {:error, String.t()}
end

defmodule Timbre.Groq do
  @moduledoc """
  The HTTP client for Groq's OpenAI-compatible API, shared by every feature
  that calls a model. One key, `GROQ_API_KEY`, read at runtime.
  """

  @base "https://api.groq.com/openai/v1"

  @doc "Whether an API key is set."
  def configured?, do: api_key() != nil

  @doc "A request with the base URL, key and timeout applied."
  def req do
    # Retries are off: a slow model call that is retried silently doubles the
    # wait for a person watching a spinner. Callers surface the error instead.
    Req.new(base_url: @base, auth: {:bearer, api_key()}, receive_timeout: 60_000, retry: false)
  end

  @doc "A sentence for a response that was not the expected success."
  def describe({:ok, %{status: status, body: body}}) do
    detail =
      case body do
        %{"error" => %{"message" => m}} -> m
        _ -> "unexpected response"
      end

    "provider returned #{status}: #{detail}"
  end

  def describe({:error, %{__exception__: true} = e}),
    do: "request failed: " <> Exception.message(e)

  def describe({:error, reason}), do: "request failed: #{inspect(reason)}"

  defp api_key do
    case Application.get_env(:timbre, __MODULE__)[:api_key] do
      key when is_binary(key) and key != "" -> key
      _ -> nil
    end
  end
end

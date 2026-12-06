defmodule Timbre.Groq do
  @moduledoc """
  The HTTP client for Groq's OpenAI-compatible API, shared by every feature
  that calls a model. One key, `GROQ_API_KEY`, read at runtime.
  """

  @base "https://api.groq.com/openai/v1"

  @doc "Whether an API key is set."
  def configured?, do: api_key() != nil

  # The longest a person watching a spinner should wait on a rate limit.
  @max_wait_ms 5_000

  @doc "A request with the base URL, key, timeout and retry rule applied."
  def req do
    Req.new(
      base_url: @base,
      auth: {:bearer, api_key()},
      receive_timeout: 60_000,
      retry: &retry_short_rate_limit/2,
      max_retries: 2
    )
  end

  @doc """
  The retry rule. The only failure worth retrying is a rate limit the
  provider says will clear within a few seconds: waiting it out is better
  than an error, but a longer wait, or any other failure, is surfaced at
  once instead of being retried behind a spinner.
  """
  def retry_short_rate_limit(_request, %Req.Response{status: 429} = response) do
    case retry_after_ms(response) do
      ms when is_integer(ms) and ms <= @max_wait_ms -> {:delay, ms}
      _ -> false
    end
  end

  def retry_short_rate_limit(_request, _response_or_exception), do: false

  defp retry_after_ms(response) do
    with [value | _] <- Req.Response.get_header(response, "retry-after"),
         {seconds, ""} when seconds >= 0 <- Float.parse(value) do
      ceil(seconds * 1000)
    else
      _ -> nil
    end
  end

  @doc "A sentence for a response that was not the expected success."
  # The provider's own rate limit message names the account and its plan,
  # which is not something to show a visitor.
  def describe({:ok, %{status: 429}}),
    do: "the model is rate limited, try again in a few seconds"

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

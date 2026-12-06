defmodule Timbre.Assistant.Groq do
  @moduledoc """
  Groq as the assistant's model: a chat completion with the effects offered
  as function tools.
  """
  @behaviour Timbre.Assistant.Provider

  alias Timbre.Assistant.Tools
  alias Timbre.Groq

  @model "openai/gpt-oss-120b"

  @impl true
  def configured?, do: Groq.configured?()

  @impl true
  def model, do: @model

  @impl true
  def next_turn(messages) do
    body = %{
      model: @model,
      temperature: 0.2,
      tools: Tools.specs(),
      tool_choice: "auto",
      messages: messages
    }

    case Req.post(Groq.req(), url: "/chat/completions", json: body) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => message} | _]} = body}} ->
        with {:ok, turn} <- parse_message(message) do
          {:ok, Map.put(turn, :usage, parse_usage(body["usage"]))}
        end

      other ->
        {:error, Groq.describe(other)}
    end
  end

  @doc """
  Read the calls and any text out of an assistant message. Function
  arguments arrive as a JSON string; one that does not decode fails the
  whole reply, since a half-read answer would apply the wrong effects.
  """
  def parse_message(%{} = message) do
    calls = message["tool_calls"] || []

    Enum.reduce_while(calls, {:ok, []}, fn call, {:ok, acc} ->
      case call do
        %{"id" => id, "function" => %{"name" => name, "arguments" => json}}
        when is_binary(json) ->
          case Jason.decode(json) do
            {:ok, arguments} ->
              {:cont, {:ok, [%{id: id, name: name, arguments: arguments} | acc]}}

            {:error, _} ->
              {:halt, {:error, "the model returned arguments that are not JSON"}}
          end

        _ ->
          {:halt, {:error, "the model returned a malformed tool call"}}
      end
    end)
    |> case do
      {:ok, calls} -> {:ok, %{calls: Enum.reverse(calls), note: note(message["content"])}}
      error -> error
    end
  end

  @doc "The token counts from a response's `usage` object, or nil without one."
  def parse_usage(%{"prompt_tokens" => prompt, "completion_tokens" => completion})
      when is_integer(prompt) and is_integer(completion),
      do: %{prompt_tokens: prompt, completion_tokens: completion}

  def parse_usage(_), do: nil

  defp note(text) when is_binary(text) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp note(_), do: nil
end

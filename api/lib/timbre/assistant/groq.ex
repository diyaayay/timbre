defmodule Timbre.Assistant.Groq do
  @moduledoc """
  Groq as the assistant's model: one chat completion with the effects offered
  as function tools.
  """
  @behaviour Timbre.Assistant.Provider

  alias Timbre.Assistant.Tools
  alias Timbre.Groq

  @model "openai/gpt-oss-120b"

  @system """
  You choose audio effects for a voice recording. The user describes the \
  sound they want. Call the tools that achieve it, each at most once, with \
  parameters that fit the request. Call only what the request needs: do not \
  add an effect the user did not ask for. The effects always run in this \
  order: filter, echo, normalize.

  If the request needs no effect, or asks for something these tools cannot \
  do (changing pitch or speed, trimming, removing a voice), call no tool and \
  say so in one short sentence.
  """

  @impl true
  def configured?, do: Groq.configured?()

  @impl true
  def suggest_effects(instruction, clip) do
    body = %{
      model: @model,
      temperature: 0.2,
      tools: Tools.specs(),
      tool_choice: "auto",
      messages: [
        %{role: "system", content: @system},
        %{role: "user", content: user_message(instruction, clip)}
      ]
    }

    case Req.post(Groq.req(), url: "/chat/completions", json: body) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => message} | _]}}} ->
        parse_message(message)

      other ->
        {:error, Groq.describe(other)}
    end
  end

  # Only facts about the clip go to the model, never its transcript: speech
  # in a recording is content, and must not be able to steer the tool calls.
  defp user_message(instruction, clip) do
    seconds = Float.round(clip.duration_ms / 1000, 1)

    "The clip is #{seconds} seconds of mono audio at #{clip.sample_rate} Hz.\n\n" <>
      "Request: " <> instruction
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
        %{"function" => %{"name" => name, "arguments" => json}} when is_binary(json) ->
          case Jason.decode(json) do
            {:ok, arguments} -> {:cont, {:ok, [%{name: name, arguments: arguments} | acc]}}
            {:error, _} -> {:halt, {:error, "the model returned arguments that are not JSON"}}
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

  defp note(text) when is_binary(text) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp note(_), do: nil
end

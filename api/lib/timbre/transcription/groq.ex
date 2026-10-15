defmodule Timbre.Transcription.Groq do
  @moduledoc """
  Groq's OpenAI-compatible API: Whisper for speech to text and a general
  chat model for the title and summary. One key, `GROQ_API_KEY`, read at
  runtime.
  """
  @behaviour Timbre.Transcription.Provider

  @base "https://api.groq.com/openai/v1"
  @stt_model "whisper-large-v3-turbo"
  @llm_model "openai/gpt-oss-120b"
  # Groq rejects audio uploads above this; ~4 minutes of our WAV.
  @max_upload 25 * 1024 * 1024

  @impl true
  def configured?, do: api_key() != nil

  @impl true
  def transcribe(wav) when byte_size(wav) > @max_upload,
    do: {:error, "recording is too large to transcribe (limit 25 MB, about four minutes)"}

  def transcribe(wav) do
    form = [
      file: {wav, filename: "recording.wav", content_type: "audio/wav"},
      model: @stt_model,
      response_format: "json"
    ]

    case Req.post(req(), url: "/audio/transcriptions", form_multipart: form) do
      {:ok, %{status: 200, body: %{"text" => text}}} -> {:ok, String.trim(text)}
      other -> {:error, describe(other)}
    end
  end

  @impl true
  def summarize(transcript) do
    body = %{
      model: @llm_model,
      temperature: 0.3,
      response_format: %{type: "json_object"},
      messages: [
        %{
          role: "system",
          content:
            "You title and summarise voice recordings. Reply with JSON only: " <>
              ~s({"title": "...", "summary": "..."}. The title is at most eight words. ) <>
              "The summary is two or three plain sentences about what was said."
        },
        %{role: "user", content: transcript}
      ]
    }

    case Req.post(req(), url: "/chat/completions", json: body) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => json}} | _]}}} ->
        parse_summary(json)

      other ->
        {:error, describe(other)}
    end
  end

  # The model is asked for JSON; still, never trust the shape.
  defp parse_summary(json) do
    case Jason.decode(json) do
      {:ok, %{"title" => title, "summary" => summary}}
      when is_binary(title) and is_binary(summary) ->
        {:ok, %{title: String.slice(String.trim(title), 0, 120), summary: String.trim(summary)}}

      _ ->
        {:error, "the model did not return a title and summary"}
    end
  end

  defp req do
    Req.new(base_url: @base, auth: {:bearer, api_key()}, receive_timeout: 60_000, retry: false)
  end

  defp api_key do
    case Application.get_env(:timbre, __MODULE__)[:api_key] do
      key when is_binary(key) and key != "" -> key
      _ -> nil
    end
  end

  defp describe({:ok, %{status: status, body: body}}) do
    detail =
      case body do
        %{"error" => %{"message" => m}} -> m
        _ -> "unexpected response"
      end

    "provider returned #{status}: #{detail}"
  end

  defp describe({:error, %{__exception__: true} = e}),
    do: "request failed: " <> Exception.message(e)

  defp describe({:error, reason}), do: "request failed: #{inspect(reason)}"
end

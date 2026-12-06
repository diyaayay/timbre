defmodule Timbre.MCP.ToolCall do
  @moduledoc """
  Runs one tool call from an MCP client.

  The arguments come from a model, so they are checked against the tool's
  schema before anything runs. A call that fails, whether on its arguments
  or in the work itself, is still a result: it comes back marked `isError`
  with a sentence the model can act on, so it can correct the call. Only a
  tool that does not exist is the caller's protocol error.
  """

  alias Timbre.Assistant
  alias Timbre.Effects
  alias Timbre.MCP.Tools
  alias Timbre.RateLimit
  alias Timbre.Recordings
  alias Timbre.Suggestions
  alias Timbre.Transcription

  @doc """
  Run the named tool. Returns `{:ok, result}` with a `CallToolResult`, which
  may itself report a failure, or `{:error, :unknown_tool}`. `opts[:client]`
  identifies the caller for rate limiting.
  """
  def run(name, arguments, opts \\ []) do
    if Tools.known?(name) do
      with :ok <- check(Tools.fetch!(name).inputSchema, arguments),
           :ok <- within_limit(name, Keyword.get(opts, :client, :local)) do
        {:ok, call(name, arguments)}
      else
        {:error, message} -> {:ok, failure(message)}
      end
    else
      {:error, :unknown_tool}
    end
  end

  # The tools that cost something share their limits with the web routes
  # that do the same work, so an agent and a browser draw on one allowance.
  @buckets %{
    "transcribe_recording" => :transcribe,
    "suggest_effects" => :suggest,
    "apply_effects" => :apply
  }

  defp within_limit(name, client) do
    with {:ok, bucket} <- Map.fetch(@buckets, name),
         {:error, seconds} <- RateLimit.check(bucket, client) do
      {:error, "too many requests, try again in #{RateLimit.wait(seconds)}"}
    else
      _ -> :ok
    end
  end

  defp call("list_recordings", _arguments) do
    recordings =
      for r <- Recordings.list_recordings() do
        %{
          id: r.id,
          title: r.title,
          duration_ms: r.duration_ms,
          sample_rate: r.sample_rate,
          created_at: r.inserted_at,
          transcribed: r.transcription_status == "done"
        }
      end

    success(%{recordings: recordings})
  end

  defp call("get_recording", %{"id" => id}) do
    with_recording(Recordings.fetch_metadata(id), id, fn r ->
      success(%{
        id: r.id,
        title: r.title,
        duration_ms: r.duration_ms,
        sample_rate: r.sample_rate,
        byte_size: r.byte_size,
        created_at: r.inserted_at,
        transcription_status: r.transcription_status,
        transcription_error: r.transcription_error,
        transcript: r.transcript,
        summary: r.summary,
        generated_title: r.ai_title
      })
    end)
  end

  defp call("transcribe_recording", %{"id" => id}) do
    if Transcription.available?() do
      with_recording(Recordings.fetch_recording(id), id, fn recording ->
        case Transcription.request(recording) do
          {:ok, pending} ->
            success(%{
              id: pending.id,
              transcription_status: pending.transcription_status,
              next: "call get_recording with this id to read the transcript when it is done"
            })

          {:error, _changeset} ->
            failure("the transcription could not be started")
        end
      end)
    else
      failure("transcription is not configured on this server")
    end
  end

  defp call("suggest_effects", %{"id" => id, "instruction" => instruction}) do
    if Assistant.available?() do
      with_recording(Recordings.fetch_recording(id), id, fn recording ->
        {result, usage} = Assistant.run(recording, instruction)
        # Logged like a suggestion made in the web app, so it can be reviewed.
        logged = usage && Suggestions.record(recording, instruction, result, usage)

        case result do
          # Named for what it is: a bare `id` beside recording ids reads as
          # another recording.
          {:ok, plan} ->
            success(
              plan
              |> Map.put(:recording_id, recording.id)
              |> Map.put(:suggestion_id, logged && logged.id)
              |> Map.put(:usage, usage)
            )

          {:error, {:invalid, message}} ->
            failure(message)

          {:error, {:provider, message}} ->
            failure("the model call failed: " <> message)
        end
      end)
    else
      failure("effect suggestions are not configured on this server")
    end
  end

  defp call("apply_effects", %{"id" => id, "steps" => steps} = arguments) do
    if Effects.available?() do
      with_recording(Recordings.fetch_recording(id), id, fn recording ->
        case Effects.apply_to(recording, steps, title: arguments["title"]) do
          {:ok, created} ->
            {:ok, applied} = Effects.chain(steps)

            success(%{
              id: created.id,
              title: created.title,
              duration_ms: created.duration_ms,
              sample_rate: created.sample_rate,
              source_id: recording.id,
              applied: applied
            })

          {:error, {:invalid, message}} ->
            failure(message)

          {:error, {:failed, message}} ->
            failure("the effects could not be applied: " <> message)
        end
      end)
    else
      failure("effects are not available on this server")
    end
  end

  defp with_recording({:ok, recording}, _id, fun), do: fun.(recording)

  defp with_recording({:error, :not_found}, id, _fun),
    do: failure("no recording has id #{id}; call list_recordings to see the ids")

  # The structured value for clients that read it, and the same value as
  # text for those that only read content.
  defp success(structured) do
    %{
      content: [%{type: "text", text: Jason.encode!(structured)}],
      structuredContent: structured,
      isError: false
    }
  end

  defp failure(message), do: %{content: [%{type: "text", text: message}], isError: true}

  # The schemas here use only what this checks: required keys, no others,
  # integers within bounds, strings with length bounds and lists with a
  # length range. What is inside a list of steps is checked by
  # `Timbre.Effects`, where the rules for effects live.
  defp check(_schema, arguments) when not is_map(arguments),
    do: {:error, "arguments must be an object"}

  defp check(schema, arguments) do
    properties = Map.new(Map.get(schema, :properties, %{}), fn {k, v} -> {to_string(k), v} end)

    with :ok <- no_unknown(arguments, properties),
         :ok <- all_required(arguments, Map.get(schema, :required, [])) do
      # Required keys were checked above; an optional one may be absent.
      Enum.find_value(properties, :ok, fn {name, property} ->
        with {:ok, value} <- Map.fetch(arguments, name),
             {:error, problem} <- value_ok(value, property) do
          {:error, "#{name} #{problem}"}
        else
          _ -> nil
        end
      end)
    end
  end

  defp no_unknown(arguments, properties) do
    case arguments |> Map.keys() |> Enum.reject(&Map.has_key?(properties, &1)) |> Enum.sort() do
      [] -> :ok
      unknown -> {:error, "unknown argument: #{Enum.join(unknown, ", ")}"}
    end
  end

  defp all_required(arguments, required) do
    case Enum.reject(required, &Map.has_key?(arguments, &1)) do
      [] -> :ok
      missing -> {:error, "missing argument: #{Enum.join(missing, ", ")}"}
    end
  end

  defp value_ok(value, %{type: "integer"} = property) do
    cond do
      not is_integer(value) ->
        {:error, "must be an integer"}

      value < Map.get(property, :minimum, value) ->
        {:error, "must be at least #{property.minimum}"}

      value > Map.get(property, :maximum, value) ->
        {:error, "is too large to be an id"}

      true ->
        :ok
    end
  end

  defp value_ok(value, %{type: "array"} = property) do
    cond do
      not is_list(value) ->
        {:error, "must be a list"}

      length(value) < property.minItems ->
        {:error, "must not be empty"}

      length(value) > property.maxItems ->
        {:error, "must have at most #{property.maxItems} items"}

      true ->
        :ok
    end
  end

  defp value_ok(value, %{type: "string"} = property) do
    cond do
      not is_binary(value) ->
        {:error, "must be a string"}

      String.length(String.trim(value)) < Map.get(property, :minLength, 0) ->
        {:error, "must not be empty"}

      String.length(value) > Map.get(property, :maxLength, String.length(value)) ->
        {:error, "must be at most #{property.maxLength} characters"}

      true ->
        :ok
    end
  end
end

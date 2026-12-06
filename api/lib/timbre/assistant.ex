defmodule Timbre.Assistant do
  @moduledoc """
  Turns a plain-language request ("cut the hiss and add a light echo") into
  effect settings.

  The model is offered the effects as tools (`Timbre.Assistant.Tools`) and
  works in a loop: it calls a tool, the call is checked, and the outcome goes
  back to it as the tool's result, an acceptance with the values used or an
  error it can correct. The loop ends when the model stops calling tools.

  Nothing the model returns is run here. Accepted calls become a plan, and
  the browser loads the plan into the sliders, where a person can see and
  change it before anything is processed or saved.
  """

  alias Timbre.Assistant.Tools
  alias Timbre.Recordings.Recording

  @max_instruction 500

  # One call per effect, room for a correction or two, and the closing turn.
  # A model that is still calling tools after this is not converging.
  @max_turns 8

  # The effect chain has one filter, one echo and one normalize stage, and
  # always runs them in this order.
  @slots %{
    "high_pass" => :filter,
    "low_pass" => :filter,
    "echo" => :echo,
    "normalize" => :normalize
  }
  @order [:filter, :echo, :normalize]

  @start %{taken: %{}, refused: [], turns: 0, prompt_tokens: 0, completion_tokens: 0}

  @system """
  You choose audio effects for a voice recording. The user describes the \
  sound they want. Call the tools that achieve it, with parameters that fit \
  the request. Call only what the request needs: do not add an effect the \
  user did not ask for. The effects always run in this order: filter, echo, \
  normalize.

  Each tool result tells you whether the effect was set. After a result, \
  call the next tool the request needs. If a result is an error, correct \
  the call or leave that effect out. When everything the request needs is \
  set, stop calling tools and reply with one short sentence saying what you \
  set and anything you could not do.

  If the request needs no effect, or asks for something these tools cannot \
  do (changing pitch or speed, trimming, removing a voice), call no tool and \
  say so in one short sentence.
  """

  def provider, do: Application.fetch_env!(:timbre, __MODULE__)[:provider]

  @doc "Whether the configured provider has its credentials."
  def available?, do: provider().configured?()

  @doc """
  Ask the model for effects that achieve `instruction` on `recording`.

  Returns the plan: `steps` in the order they run, `skipped` for effects the
  model asked for that could not be used and why, and `note` for what it
  said at the end. `{:error, {:invalid, message}}` means the request itself
  was unusable; `{:error, {:provider, message}}` means a model call failed.
  """
  def suggest_effects(%Recording{} = recording, instruction) do
    {result, _usage} = run(recording, instruction)
    result
  end

  @doc """
  `suggest_effects/2` together with what the run cost: model turns, tokens
  in and out, and wall-clock time. The cost is reported for failed runs too,
  since a run that fails on its third turn still spent two. It is `nil` when
  the instruction was rejected before any model call.
  """
  def run(%Recording{} = recording, instruction) do
    case check_instruction(instruction) do
      {:ok, instruction} ->
        messages = [
          %{role: "system", content: @system},
          %{role: "user", content: user_message(instruction, recording)}
        ]

        started = System.monotonic_time(:millisecond)
        {result, state} = loop(messages, @start, 1)

        {result,
         %{
           turns: state.turns,
           prompt_tokens: state.prompt_tokens,
           completion_tokens: state.completion_tokens,
           duration_ms: System.monotonic_time(:millisecond) - started
         }}

      error ->
        {error, nil}
    end
  end

  defp check_instruction(text) when is_binary(text) do
    case String.trim(text) do
      "" ->
        {:error, {:invalid, "describe the sound you want"}}

      trimmed ->
        if String.length(trimmed) > @max_instruction,
          do: {:error, {:invalid, "keep the description under #{@max_instruction} characters"}},
          else: {:ok, trimmed}
    end
  end

  defp check_instruction(_), do: {:error, {:invalid, "describe the sound you want"}}

  # Only facts about the clip go to the model, never its transcript: speech
  # in a recording is content, and must not be able to steer the tool calls.
  defp user_message(instruction, recording) do
    seconds = Float.round(recording.duration_ms / 1000, 1)

    "The clip is #{seconds} seconds of mono audio at #{recording.sample_rate} Hz.\n\n" <>
      "Request: " <> instruction
  end

  defp loop(messages, state, turn) do
    case provider().next_turn(messages) do
      {:error, reason} ->
        {{:error, {:provider, reason}}, state}

      {:ok, %{calls: [], note: note} = reply} ->
        state = count(state, reply)
        {{:ok, plan(state, note)}, state}

      {:ok, %{calls: calls, note: note} = reply} ->
        {results, state} = Enum.map_reduce(calls, count(state, reply), &apply_call/2)

        if turn >= @max_turns do
          {{:ok, plan(state, nil)}, state}
        else
          loop(messages ++ [assistant_message(calls, note) | results], state, turn + 1)
        end
    end
  end

  # A provider that reports no token counts still has its turns counted.
  defp count(state, reply) do
    usage = Map.get(reply, :usage) || %{}

    %{
      state
      | turns: state.turns + 1,
        prompt_tokens: state.prompt_tokens + Map.get(usage, :prompt_tokens, 0),
        completion_tokens: state.completion_tokens + Map.get(usage, :completion_tokens, 0)
    }
  end

  # Check one call, record the outcome, and phrase it as the tool's result.
  defp apply_call(%{id: id, name: name, arguments: arguments}, state) do
    {content, state} =
      with {:ok, step} <- Tools.to_step(name, arguments),
           :ok <- stage_free(state.taken, step) do
        {"ok: " <> describe(step), put_in(state.taken[slot(step)], step)}
      else
        {:error, reason} ->
          refusal = %{effect: to_string(name), reason: reason}
          {"error: " <> reason, %{state | refused: [refusal | state.refused]}}
      end

    {%{role: "tool", tool_call_id: id, content: content}, state}
  end

  # The same effect again is the model revising its choice; a different
  # effect for a stage that is taken cannot be combined with the first.
  defp stage_free(taken, step) do
    case taken[slot(step)] do
      nil -> :ok
      %{effect: effect} when effect == step.effect -> :ok
      %{effect: effect} -> {:error, "#{effect} already uses the #{slot(step)} stage"}
    end
  end

  defp slot(step), do: Map.fetch!(@slots, step.effect)

  # The values after range checks, so the model knows what was really set.
  defp describe(step) do
    values = Enum.map_join(step.params, ", ", fn {name, value} -> "#{name}=#{value}" end)
    "#{step.effect} set with #{values}"
  end

  defp assistant_message(calls, note) do
    %{
      role: "assistant",
      content: note,
      tool_calls:
        for call <- calls do
          %{
            id: call.id,
            type: "function",
            function: %{name: call.name, arguments: Jason.encode!(call.arguments)}
          }
        end
    }
  end

  defp plan(state, note) do
    steps = for stage <- @order, step = state.taken[stage], do: step
    set = MapSet.new(steps, & &1.effect)

    # A call that was refused and then corrected is not worth reporting.
    skipped =
      state.refused
      |> Enum.reject(&MapSet.member?(set, &1.effect))
      |> Enum.uniq_by(& &1.effect)
      |> Enum.reverse()

    %{steps: steps, skipped: skipped, note: note}
  end
end

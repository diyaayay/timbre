defmodule Timbre.Assistant do
  @moduledoc """
  Turns a plain-language request ("cut the hiss and add a light echo") into
  effect settings.

  The model is offered the effects as tools (`Timbre.Assistant.Tools`) and
  answers with tool calls. Nothing it returns is run here: each call is
  checked, the valid ones become a plan, and the browser applies the plan to
  the sliders where a person can see and change it before anything is
  processed or saved.
  """

  alias Timbre.Assistant.Tools
  alias Timbre.Recordings.Recording

  @max_instruction 500

  # The effect chain has one filter, one echo and one normalize stage, and
  # always runs them in this order.
  @slots %{
    "high_pass" => :filter,
    "low_pass" => :filter,
    "echo" => :echo,
    "normalize" => :normalize
  }
  @order [:filter, :echo, :normalize]

  def provider, do: Application.fetch_env!(:timbre, __MODULE__)[:provider]

  @doc "Whether the configured provider has its credentials."
  def available?, do: provider().configured?()

  @doc """
  Ask the model for effects that achieve `instruction` on `recording`.

  Returns the plan: `steps` in the order they run, `skipped` for calls that
  could not be used and why, and `note` for anything the model said in text.
  `{:error, {:invalid, message}}` means the request itself was unusable;
  `{:error, {:provider, message}}` means the model call failed.
  """
  def suggest_effects(%Recording{} = recording, instruction) do
    with {:ok, instruction} <- check_instruction(instruction),
         clip = %{duration_ms: recording.duration_ms, sample_rate: recording.sample_rate},
         {:ok, %{calls: calls, note: note}} <- ask(instruction, clip) do
      {:ok, Map.put(plan(calls), :note, note)}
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

  defp ask(instruction, clip) do
    case provider().suggest_effects(instruction, clip) do
      {:ok, _} = ok -> ok
      {:error, reason} -> {:error, {:provider, reason}}
    end
  end

  @doc """
  Build a plan from raw tool calls. A call that fails its check, or asks for
  a stage another call already took, is listed under `skipped` with the
  reason instead of failing the plan: the rest is still useful.
  """
  def plan(calls) do
    {taken, skipped} =
      Enum.reduce(calls, {%{}, []}, fn %{name: name, arguments: arguments}, {taken, skipped} ->
        with {:ok, step} <- Tools.to_step(name, arguments),
             slot = Map.fetch!(@slots, step.effect),
             :ok <- free(taken, slot) do
          {Map.put(taken, slot, step), skipped}
        else
          {:error, reason} -> {taken, [%{effect: to_string(name), reason: reason} | skipped]}
        end
      end)

    %{
      steps: for(slot <- @order, step = taken[slot], do: step),
      skipped: Enum.reverse(skipped)
    }
  end

  defp free(taken, slot) do
    case taken do
      %{^slot => %{effect: effect}} -> {:error, "#{effect} already uses the #{slot} stage"}
      _ -> :ok
    end
  end
end

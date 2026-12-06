defmodule Timbre.Assistant.FakeProvider do
  @moduledoc """
  Deterministic stand-in for the assistant's model. Tests choose the outcome
  with a word in the instruction, so no process state or mocking library is
  needed.
  """
  @behaviour Timbre.Assistant.Provider

  @impl true
  def configured?, do: true

  @impl true
  def suggest_effects(instruction, clip) do
    cond do
      instruction =~ "unreachable" ->
        {:error, "provider returned 503: overloaded"}

      instruction =~ "nothing" ->
        {:ok, %{calls: [], note: "The clip needs no effect."}}

      instruction =~ "both filters" ->
        {:ok,
         %{
           calls: [
             %{name: "high_pass", arguments: %{"cutoff_hz" => 100}},
             %{name: "low_pass", arguments: %{"cutoff_hz" => 8000}}
           ],
           note: nil
         }}

      instruction =~ "garbage" ->
        {:ok,
         %{
           calls: [
             %{name: "delete_recording", arguments: %{}},
             %{name: "echo", arguments: %{"delay_ms" => "long"}},
             %{name: "normalize", arguments: %{"target_peak" => 0.9}}
           ],
           note: nil
         }}

      instruction =~ "clip facts" ->
        {:ok, %{calls: [], note: "#{clip.duration_ms} ms at #{clip.sample_rate} Hz"}}

      true ->
        # Deliberately out of run order, to show the plan sorts the steps.
        {:ok,
         %{
           calls: [
             %{name: "normalize", arguments: %{"target_peak" => 0.95}},
             %{name: "echo", arguments: %{"delay_ms" => 250, "feedback" => 0.3, "mix" => 0.25}},
             %{name: "low_pass", arguments: %{"cutoff_hz" => 7000}}
           ],
           note: nil
         }}
    end
  end
end

defmodule Timbre.Assistant.FakeProvider do
  @moduledoc """
  Deterministic stand-in for the assistant's model. A word in the user's
  request picks a script, and the number of turns already taken picks the
  line, so tests need no process state or mocking library.
  """
  @behaviour Timbre.Assistant.Provider

  @impl true
  def configured?, do: true

  @impl true
  def model, do: "fake-model"

  @impl true
  def next_turn(messages) do
    request = Enum.find(messages, &(&1.role == "user")).content
    turn = Enum.count(messages, &(&1.role == "assistant"))
    last_result = messages |> Enum.filter(&(&1.role == "tool")) |> List.last()

    cond do
      request =~ "unreachable" ->
        {:error, "provider returned 503: overloaded"}

      request =~ "fails midway" and turn == 1 ->
        {:error, "provider returned 500: internal error"}

      request =~ "never stops" ->
        calls([{"normalize", %{"target_peak" => 0.9}}], turn)

      request =~ "clip facts" ->
        say(request)

      request =~ "echo the result" and turn > 0 ->
        say(last_result.content)

      true ->
        case Enum.at(script(request), turn) do
          nil -> say("Done.")
          text when is_binary(text) -> say(text)
          list -> calls(list, turn)
        end
    end
  end

  defp script(request) do
    cond do
      request =~ "nothing" ->
        ["The clip needs no effect."]

      request =~ "both filters" ->
        [[{"high_pass", %{"cutoff_hz" => 100}}], [{"low_pass", %{"cutoff_hz" => 8000}}]]

      # Two calls in one turn, both unusable, then a good one.
      request =~ "garbage" ->
        [
          [{"delete_recording", %{}}, {"echo", %{"delay_ms" => "long"}}],
          [{"normalize", %{"target_peak" => 0.9}}]
        ]

      request =~ "corrects itself" ->
        [
          [{"echo", %{"delay_ms" => "long"}}],
          [{"echo", %{"delay_ms" => 300, "feedback" => 0.5, "mix" => 0.4}}]
        ]

      request =~ "revises" ->
        [[{"low_pass", %{"cutoff_hz" => 3000}}], [{"low_pass", %{"cutoff_hz" => 7000}}]]

      request =~ "echo the result" ->
        [[{"echo", %{"delay_ms" => 5000, "feedback" => 0.3, "mix" => 0.25}}]]

      # One call per turn and out of run order, as the real model behaves.
      true ->
        [
          [{"normalize", %{"target_peak" => 0.95}}],
          [{"echo", %{"delay_ms" => 250, "feedback" => 0.3, "mix" => 0.25}}],
          [{"low_pass", %{"cutoff_hz" => 7000}}],
          "Set a low-pass filter, a light echo and normalize."
        ]
    end
  end

  # Every turn costs the same, so a run's totals are its turns times these.
  @usage %{prompt_tokens: 100, completion_tokens: 10}

  defp say(text), do: {:ok, %{calls: [], note: text, usage: @usage}}

  defp calls(list, turn) do
    calls =
      for {{name, arguments}, i} <- Enum.with_index(list),
          do: %{id: "call_#{turn}_#{i}", name: name, arguments: arguments}

    {:ok, %{calls: calls, note: nil, usage: @usage}}
  end
end

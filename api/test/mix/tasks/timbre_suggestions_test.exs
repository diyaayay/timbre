defmodule Mix.Tasks.Timbre.SuggestionsTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Timbre.Suggestions, as: Task
  alias Timbre.Suggestions.Suggestion

  @summary %{
    runs: 2,
    failed: 1,
    up: 0,
    down: 1,
    avg_turns: 2.5,
    avg_tokens: 1234.5,
    avg_duration_ms: 1840.0
  }

  @run %Suggestion{
    id: 7,
    instruction: "cut the hiss",
    model: "some-model",
    outcome: "ok",
    turns: 2,
    prompt_tokens: 900,
    completion_tokens: 60,
    duration_ms: 1500
  }

  test "prints the totals, then one block per run" do
    rated = %{
      @run
      | rating: "down",
        plan: %{"steps" => [%{"effect" => "low_pass", "params" => %{"cutoff_hz" => 7000}}]}
    }

    assert Task.render(@summary, [rated]) == """
           2 runs, 1 failed; rated 0 up, 1 down; average 2.5 turns, 1235 tokens, 1.8 s

           #7 [down] "cut the hiss"
               low_pass cutoff_hz=7000
               2 turns, 960 tokens, 1500 ms, some-model\
           """
  end

  test "shows a declined request and a failed one" do
    declined = %{@run | plan: %{"steps" => [], "note" => "Pitch cannot be changed."}}
    failed = %{@run | outcome: "failed", error: "provider returned 503: overloaded"}

    text = Task.render(@summary, [declined, failed])

    assert text =~ "[unrated]"
    assert text =~ "no effect: Pitch cannot be changed."
    assert text =~ "failed: provider returned 503: overloaded"
  end

  test "says so when nothing is logged" do
    assert Task.render(%{@summary | runs: 0}, []) == "no runs logged\n"
  end
end

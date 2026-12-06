defmodule Timbre.AssistantTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.{Assistant, Recordings}

  setup do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, recording: recording}
  end

  describe "suggest_effects/2" do
    test "collects one call per turn into steps in the order the effects run", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "less hiss, a little echo") ==
               {:ok,
                %{
                  steps: [
                    %{effect: "low_pass", params: %{"cutoff_hz" => 7000}},
                    %{
                      effect: "echo",
                      params: %{"delay_ms" => 250, "feedback" => 0.3, "mix" => 0.25}
                    },
                    %{effect: "normalize", params: %{"target_peak" => 0.95}}
                  ],
                  skipped: [],
                  note: "Set a low-pass filter, a light echo and normalize."
                }}
    end

    test "tells the model the clip's duration and sample rate", %{recording: rec} do
      assert {:ok, %{note: note}} = Assistant.suggest_effects(rec, "clip facts")
      assert note =~ "1.0 seconds of mono audio at 48000 Hz"
      assert note =~ "Request: clip facts"
    end

    test "an answer with no calls is an empty plan with the model's note", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "do nothing") ==
               {:ok, %{steps: [], skipped: [], note: "The clip needs no effect."}}
    end

    test "feeds each outcome back as the tool result, with the values used", %{recording: rec} do
      # The delay is over the limit; the model must be told what was set.
      assert {:ok, %{note: note}} = Assistant.suggest_effects(rec, "echo the result")
      assert note == "ok: echo set with delay_ms=800, feedback=0.3, mix=0.25"
    end

    test "keeps the first filter and reports the second", %{recording: rec} do
      assert {:ok, plan} = Assistant.suggest_effects(rec, "both filters please")
      assert [%{effect: "high_pass"}] = plan.steps

      assert plan.skipped == [
               %{effect: "low_pass", reason: "high_pass already uses the filter stage"}
             ]
    end

    test "skips calls that fail their check and keeps the rest", %{recording: rec} do
      assert {:ok, plan} = Assistant.suggest_effects(rec, "garbage")
      assert plan.steps == [%{effect: "normalize", params: %{"target_peak" => 0.9}}]

      assert plan.skipped == [
               %{effect: "delete_recording", reason: ~s(unknown effect "delete_recording")},
               %{effect: "echo", reason: "echo needs a number for delay_ms"}
             ]
    end

    test "a refused call the model then corrects is not reported", %{recording: rec} do
      assert {:ok, plan} = Assistant.suggest_effects(rec, "corrects itself")

      assert plan.steps == [
               %{effect: "echo", params: %{"delay_ms" => 300, "feedback" => 0.5, "mix" => 0.4}}
             ]

      assert plan.skipped == []
    end

    test "calling the same effect again replaces the earlier values", %{recording: rec} do
      assert {:ok, plan} = Assistant.suggest_effects(rec, "revises")
      assert plan.steps == [%{effect: "low_pass", params: %{"cutoff_hz" => 7000}}]
      assert plan.skipped == []
    end

    test "stops a model that never stops calling tools and keeps the plan", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "never stops") ==
               {:ok,
                %{
                  steps: [%{effect: "normalize", params: %{"target_peak" => 0.9}}],
                  skipped: [],
                  note: nil
                }}
    end

    test "trims the instruction and rejects an empty or oversized one", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "   ") ==
               {:error, {:invalid, "describe the sound you want"}}

      assert Assistant.suggest_effects(rec, nil) ==
               {:error, {:invalid, "describe the sound you want"}}

      assert {:error, {:invalid, message}} =
               Assistant.suggest_effects(rec, String.duplicate("a", 501))

      assert message =~ "under 500 characters"
    end

    test "a failed model call is a provider error, on any turn", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "unreachable") ==
               {:error, {:provider, "provider returned 503: overloaded"}}

      assert Assistant.suggest_effects(rec, "fails midway") ==
               {:error, {:provider, "provider returned 500: internal error"}}
    end
  end

  describe "run/2" do
    test "reports turns, tokens and time alongside the plan", %{recording: rec} do
      assert {{:ok, %{steps: [_, _, _]}}, usage} = Assistant.run(rec, "less hiss, a little echo")

      assert %{turns: 4, prompt_tokens: 400, completion_tokens: 40} = usage
      assert usage.duration_ms >= 0
    end

    test "reports what a failed run spent before it failed", %{recording: rec} do
      assert {{:error, {:provider, _}}, %{turns: 1, prompt_tokens: 100}} =
               Assistant.run(rec, "fails midway")
    end

    test "counts every turn of a run that hit the cap", %{recording: rec} do
      assert {{:ok, _}, %{turns: 8}} = Assistant.run(rec, "never stops")
    end

    test "has no cost when the instruction is rejected", %{recording: rec} do
      assert Assistant.run(rec, "  ") ==
               {{:error, {:invalid, "describe the sound you want"}}, nil}
    end
  end
end

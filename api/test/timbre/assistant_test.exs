defmodule Timbre.AssistantTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.{Assistant, Recordings}

  setup do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, recording: recording}
  end

  describe "suggest_effects/2" do
    test "returns the model's calls as steps in the order the effects run", %{recording: rec} do
      assert {:ok, plan} = Assistant.suggest_effects(rec, "less hiss, a little echo")

      assert plan.steps == [
               %{effect: "low_pass", params: %{"cutoff_hz" => 7000}},
               %{effect: "echo", params: %{"delay_ms" => 250, "feedback" => 0.3, "mix" => 0.25}},
               %{effect: "normalize", params: %{"target_peak" => 0.95}}
             ]

      assert plan.skipped == []
      assert plan.note == nil
    end

    test "passes the clip's duration and sample rate to the model", %{recording: rec} do
      assert {:ok, %{note: "1000 ms at 48000 Hz"}} = Assistant.suggest_effects(rec, "clip facts")
    end

    test "an answer with no calls is an empty plan with the model's note", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "do nothing") ==
               {:ok, %{steps: [], skipped: [], note: "The clip needs no effect."}}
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

    test "trims the instruction and rejects an empty or oversized one", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "   ") ==
               {:error, {:invalid, "describe the sound you want"}}

      assert Assistant.suggest_effects(rec, nil) ==
               {:error, {:invalid, "describe the sound you want"}}

      assert {:error, {:invalid, message}} =
               Assistant.suggest_effects(rec, String.duplicate("a", 501))

      assert message =~ "under 500 characters"
    end

    test "a failed model call is a provider error", %{recording: rec} do
      assert Assistant.suggest_effects(rec, "unreachable") ==
               {:error, {:provider, "provider returned 503: overloaded"}}
    end
  end
end

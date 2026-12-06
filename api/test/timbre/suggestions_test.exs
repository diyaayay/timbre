defmodule Timbre.SuggestionsTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings
  alias Timbre.Suggestions

  @usage %{turns: 2, prompt_tokens: 200, completion_tokens: 20, duration_ms: 900}
  @plan %{
    steps: [%{effect: "low_pass", params: %{"cutoff_hz" => 7000}}],
    skipped: [],
    note: "Set a low-pass filter."
  }

  setup do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, recording: recording}
  end

  defp record(recording, opts \\ []) do
    result = Keyword.get(opts, :result, {:ok, @plan})
    Suggestions.record(recording, "  less hiss ", result, Keyword.get(opts, :usage, @usage))
  end

  describe "record/4" do
    test "stores a successful run with its plan and cost", %{recording: rec} do
      logged = record(rec)

      assert logged.recording_id == rec.id
      assert logged.instruction == "less hiss"
      assert logged.outcome == "ok"
      assert logged.model == "fake-model"
      assert logged.rating == nil
      assert %{turns: 2, prompt_tokens: 200, completion_tokens: 20, duration_ms: 900} = logged

      # Read back, the plan is what JSON made of it.
      assert Suggestions.get_suggestion!(logged.id).plan == %{
               "steps" => [%{"effect" => "low_pass", "params" => %{"cutoff_hz" => 7000}}],
               "skipped" => [],
               "note" => "Set a low-pass filter."
             }
    end

    test "stores a failed run with the reason and no plan", %{recording: rec} do
      logged = record(rec, result: {:error, {:provider, "provider returned 503: overloaded"}})

      assert logged.outcome == "failed"
      assert logged.error == "provider returned 503: overloaded"
      assert logged.plan == nil
    end

    test "returns nil rather than raising when the run cannot be stored", %{recording: rec} do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert record(rec, usage: %{@usage | turns: nil}) == nil
        end)

      assert log =~ "could not log a suggestion"
    end

    test "a run outlives its recording", %{recording: rec} do
      logged = record(rec)
      {:ok, _} = Recordings.delete_recording(rec)

      assert Suggestions.get_suggestion!(logged.id).recording_id == nil
    end
  end

  describe "rate/2" do
    test "sets and changes the rating", %{recording: rec} do
      logged = record(rec)

      assert {:ok, %{rating: "up"}} = Suggestions.rate(logged, "up")
      assert {:ok, %{rating: "down"}} = Suggestions.rate(logged, "down")
      assert Suggestions.get_suggestion!(logged.id).rating == "down"
    end

    test "accepts nothing but up and down", %{recording: rec} do
      logged = record(rec)

      for bad <- ["maybe", "", nil, 5] do
        assert {:error, changeset} = Suggestions.rate(logged, bad)
        assert %{rating: [_]} = errors_on(changeset)
      end
    end
  end

  describe "list_suggestions/1" do
    test "is newest first and can be narrowed to one rating", %{recording: rec} do
      first = record(rec)
      second = record(rec)
      {:ok, _} = Suggestions.rate(first, "down")

      assert Enum.map(Suggestions.list_suggestions(), & &1.id) == [second.id, first.id]
      assert Enum.map(Suggestions.list_suggestions(rating: "down"), & &1.id) == [first.id]
      assert Suggestions.list_suggestions(rating: "up") == []
      assert [_] = Suggestions.list_suggestions(limit: 1)
    end
  end

  describe "summary/0" do
    test "is all zeroes with no runs" do
      assert Suggestions.summary() == %{
               runs: 0,
               failed: 0,
               up: 0,
               down: 0,
               avg_turns: 0,
               avg_tokens: 0,
               avg_duration_ms: 0
             }
    end

    test "counts outcomes and ratings and averages the cost", %{recording: rec} do
      {:ok, _} = Suggestions.rate(record(rec), "up")
      {:ok, _} = Suggestions.rate(record(rec), "down")

      record(rec,
        result: {:error, {:provider, "down"}},
        usage: %{turns: 5, prompt_tokens: 500, completion_tokens: 50, duration_ms: 3000}
      )

      assert Suggestions.summary() == %{
               runs: 3,
               failed: 1,
               up: 1,
               down: 1,
               avg_turns: 3.0,
               avg_tokens: 330.0,
               avg_duration_ms: 1600.0
             }
    end
  end
end

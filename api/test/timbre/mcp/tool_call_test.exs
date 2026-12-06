defmodule Timbre.MCP.ToolCallTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.MCP.ToolCall
  alias Timbre.Recordings

  defp recording(title) do
    {:ok, recording} =
      Recordings.create_recording(%{"title" => title, "data" => one_second_wav()})

    recording
  end

  # As a client receives it.
  defp run(name, arguments \\ %{}) do
    {:ok, result} = ToolCall.run(name, arguments)
    result |> Jason.encode!() |> Jason.decode!()
  end

  defp error_text(name, arguments) do
    assert %{"isError" => true, "content" => [%{"type" => "text", "text" => text}]} =
             result = run(name, arguments)

    refute Map.has_key?(result, "structuredContent")
    text
  end

  test "an unknown tool is not a result" do
    assert ToolCall.run("delete_recording", %{}) == {:error, :unknown_tool}
  end

  describe "list_recordings" do
    test "returns metadata, newest first, as structured content and as text" do
      first = recording("first")
      second = recording("second")

      assert %{"isError" => false, "structuredContent" => structured, "content" => [content]} =
               run("list_recordings")

      assert [%{"id" => id_a, "title" => "second"}, %{"id" => id_b, "title" => "first"}] =
               structured["recordings"]

      assert {id_a, id_b} == {second.id, first.id}

      assert hd(structured["recordings"]) == %{
               "id" => second.id,
               "title" => "second",
               "duration_ms" => 1000,
               "sample_rate" => 48_000,
               "created_at" => DateTime.to_iso8601(second.inserted_at),
               "transcribed" => false
             }

      assert content["type"] == "text"
      assert Jason.decode!(content["text"]) == structured
    end

    test "is an empty list with nothing saved" do
      assert run("list_recordings")["structuredContent"] == %{"recordings" => []}
    end

    test "says whether a transcript exists" do
      rec = recording("spoken")
      Timbre.Transcription.run(rec.id)

      assert [%{"transcribed" => true}] =
               run("list_recordings")["structuredContent"]["recordings"]
    end

    test "takes no arguments" do
      assert error_text("list_recordings", %{"limit" => 5}) == "unknown argument: limit"
    end
  end

  describe "get_recording" do
    test "returns the details and never the audio" do
      rec = recording("take")

      assert %{"isError" => false, "structuredContent" => structured} =
               result = run("get_recording", %{"id" => rec.id})

      assert structured == %{
               "id" => rec.id,
               "title" => "take",
               "duration_ms" => 1000,
               "sample_rate" => 48_000,
               "byte_size" => rec.byte_size,
               "created_at" => DateTime.to_iso8601(rec.inserted_at),
               "transcription_status" => nil,
               "transcription_error" => nil,
               "transcript" => nil,
               "summary" => nil,
               "generated_title" => nil
             }

      refute Jason.encode!(result) =~ "RIFF"
    end

    test "includes the transcript, summary and title once transcribed" do
      rec = recording("spoken")
      Timbre.Transcription.run(rec.id)

      assert %{
               "transcription_status" => "done",
               "transcript" => "fake transcript of " <> _,
               "summary" => "Summary of: " <> _,
               "generated_title" => "Fake title"
             } = run("get_recording", %{"id" => rec.id})["structuredContent"]
    end

    test "an id with no recording is an error the model can act on" do
      assert error_text("get_recording", %{"id" => 999_999}) ==
               "no recording has id 999999; call list_recordings to see the ids"
    end
  end

  describe "transcribe_recording" do
    test "starts the job and says how to read the result" do
      rec = recording("spoken")

      assert run("transcribe_recording", %{"id" => rec.id})["structuredContent"] == %{
               "id" => rec.id,
               "transcription_status" => "pending",
               "next" => "call get_recording with this id to read the transcript when it is done"
             }

      await_background_jobs()

      assert %{"transcription_status" => "done", "transcript" => "fake transcript of " <> _} =
               run("get_recording", %{"id" => rec.id})["structuredContent"]
    end

    test "a second call while the first is running starts nothing new" do
      rec = recording("spoken")

      run("transcribe_recording", %{"id" => rec.id})
      assert %{"isError" => false} = run("transcribe_recording", %{"id" => rec.id})

      await_background_jobs()
    end

    test "an id with no recording is an error" do
      assert error_text("transcribe_recording", %{"id" => 999_999}) =~
               "no recording has id 999999"
    end

    test "says so when no speech model is configured" do
      original = Application.fetch_env!(:timbre, Timbre.Transcription)
      Application.put_env(:timbre, Timbre.Transcription, provider: Timbre.Transcription.Groq)
      on_exit(fn -> Application.put_env(:timbre, Timbre.Transcription, original) end)

      rec = recording("spoken")

      assert error_text("transcribe_recording", %{"id" => rec.id}) ==
               "transcription is not configured on this server"
    end
  end

  describe "suggest_effects" do
    test "returns the effect settings, what the run cost and its id" do
      rec = recording("hissy")

      assert %{"isError" => false, "structuredContent" => structured} =
               run("suggest_effects", %{"id" => rec.id, "instruction" => "less hiss, some echo"})

      assert [
               %{"effect" => "low_pass", "params" => %{"cutoff_hz" => 7000}},
               %{"effect" => "echo"},
               %{"effect" => "normalize"}
             ] = structured["steps"]

      assert structured["skipped"] == []
      assert structured["note"] == "Set a low-pass filter, a light echo and normalize."

      assert %{"turns" => 4, "prompt_tokens" => 400, "completion_tokens" => 40} =
               structured["usage"]

      assert structured["recording_id"] == rec.id
      assert is_integer(structured["suggestion_id"])
      refute Map.has_key?(structured, "id")
    end

    test "logs the run like one made in the web app" do
      rec = recording("hissy")

      id =
        run("suggest_effects", %{"id" => rec.id, "instruction" => "some echo"})
        |> get_in(["structuredContent", "suggestion_id"])

      logged = Timbre.Suggestions.get_suggestion!(id)
      assert logged.recording_id == rec.id
      assert logged.instruction == "some echo"
      assert logged.outcome == "ok"
    end

    test "a request no effect can meet is a result with no steps, not an error" do
      rec = recording("fine")

      assert %{"isError" => false, "structuredContent" => %{"steps" => [], "note" => note}} =
               run("suggest_effects", %{"id" => rec.id, "instruction" => "nothing"})

      assert note == "The clip needs no effect."
    end

    test "a failed model call is an error, and is logged" do
      rec = recording("hissy")

      assert error_text("suggest_effects", %{"id" => rec.id, "instruction" => "unreachable"}) ==
               "the model call failed: provider returned 503: overloaded"

      assert [%{outcome: "failed"}] = Timbre.Suggestions.list_suggestions()
    end

    test "the instruction must be a non-empty string within the limit" do
      rec = recording("hissy")

      call = fn instruction ->
        error_text("suggest_effects", %{"id" => rec.id, "instruction" => instruction})
      end

      assert call.("   ") == "instruction must not be empty"
      assert call.(42) == "instruction must be a string"
      assert call.(String.duplicate("a", 501)) == "instruction must be at most 500 characters"
      assert Timbre.Suggestions.list_suggestions() == []
    end

    test "an id with no recording is an error" do
      assert error_text("suggest_effects", %{"id" => 999_999, "instruction" => "echo"}) =~
               "no recording has id 999999"
    end

    test "says so when no model is configured" do
      original = Application.fetch_env!(:timbre, Timbre.Assistant)
      Application.put_env(:timbre, Timbre.Assistant, provider: Timbre.Assistant.Groq)
      on_exit(fn -> Application.put_env(:timbre, Timbre.Assistant, original) end)

      rec = recording("hissy")

      assert error_text("suggest_effects", %{"id" => rec.id, "instruction" => "echo"}) ==
               "effect suggestions are not configured on this server"
    end
  end

  describe "apply_effects" do
    @normalize [%{"effect" => "normalize", "params" => %{"target_peak" => 0.9}}]

    test "saves a new recording and reports what was applied" do
      rec = recording("take")

      assert %{"isError" => false, "structuredContent" => structured} =
               run("apply_effects", %{"id" => rec.id, "steps" => @normalize})

      assert %{
               "id" => new_id,
               "title" => "take (effects)",
               "duration_ms" => 1000,
               "sample_rate" => 48_000,
               "source_id" => source_id,
               "applied" => [%{"effect" => "normalize", "params" => %{"target_peak" => 0.9}}]
             } = structured

      assert source_id == rec.id
      assert new_id != rec.id
      assert Recordings.get_recording!(rec.id).data == rec.data
      assert <<"RIFF", _::binary>> = Recordings.get_recording!(new_id).data
    end

    test "takes the steps suggest_effects returned, and a title" do
      rec = recording("hissy")

      steps =
        run("suggest_effects", %{"id" => rec.id, "instruction" => "less hiss, some echo"})
        |> get_in(["structuredContent", "steps"])

      assert %{"title" => "cleaned", "applied" => applied} =
               run("apply_effects", %{"id" => rec.id, "steps" => steps, "title" => "cleaned"})
               |> Map.fetch!("structuredContent")

      assert Enum.map(applied, & &1["effect"]) == ~w(low_pass echo normalize)
    end

    test "reports the values used after range checks" do
      rec = recording("take")
      steps = [%{"effect" => "low_pass", "params" => %{"cutoff_hz" => 99_999}}]

      assert [%{"params" => %{"cutoff_hz" => 16_000}}] =
               run("apply_effects", %{"id" => rec.id, "steps" => steps})
               |> get_in(["structuredContent", "applied"])
    end

    test "unusable steps are an error the model can act on, and save nothing" do
      rec = recording("take")
      call = fn steps -> error_text("apply_effects", %{"id" => rec.id, "steps" => steps}) end

      assert call.([]) == "steps must not be empty"
      assert call.("normalize") == "steps must be a list"
      assert call.(List.duplicate(hd(@normalize), 4)) == "steps must have at most 3 items"
      assert call.([%{"effect" => "reverb", "params" => %{}}]) == ~s(unknown effect "reverb")
      assert call.(@normalize ++ @normalize) == "normalize is listed twice"

      assert call.([
               %{"effect" => "high_pass", "params" => %{"cutoff_hz" => 100}},
               %{"effect" => "low_pass", "params" => %{"cutoff_hz" => 8000}}
             ]) == "high_pass already uses the filter stage"

      assert length(Recordings.list_recordings()) == 1
    end

    test "an unusable title is an error" do
      rec = recording("take")

      assert error_text("apply_effects", %{"id" => rec.id, "steps" => @normalize, "title" => " "}) ==
               "title must not be empty"

      assert error_text("apply_effects", %{
               "id" => rec.id,
               "steps" => @normalize,
               "title" => String.duplicate("a", 121)
             }) == "title must be at most 120 characters"
    end

    test "an id with no recording is an error" do
      assert error_text("apply_effects", %{"id" => 999_999, "steps" => @normalize}) =~
               "no recording has id 999999"
    end

    test "says so when the effects command is not installed" do
      original = Application.fetch_env!(:timbre, Timbre.Effects)
      Application.put_env(:timbre, Timbre.Effects, binary: "/nonexistent/timbre-fx")
      on_exit(fn -> Application.put_env(:timbre, Timbre.Effects, original) end)

      rec = recording("take")

      assert error_text("apply_effects", %{"id" => rec.id, "steps" => @normalize}) ==
               "effects are not available on this server"
    end
  end

  describe "arguments" do
    test "must be an object" do
      assert error_text("get_recording", [1]) == "arguments must be an object"
    end

    test "must include what the tool requires" do
      assert error_text("get_recording", %{}) == "missing argument: id"
    end

    test "must have the right type and range" do
      assert error_text("get_recording", %{"id" => "7"}) == "id must be an integer"
      assert error_text("get_recording", %{"id" => 1.5}) == "id must be an integer"
      assert error_text("get_recording", %{"id" => nil}) == "id must be an integer"
      assert error_text("get_recording", %{"id" => 0}) == "id must be at least 1"
    end

    # Past 64 bits the database would raise instead of finding nothing.
    test "must be an id the database could hold" do
      huge = 100_000_000_000_000_000_000_000_000_000

      for {tool, arguments} <- [
            {"get_recording", %{"id" => huge}},
            {"transcribe_recording", %{"id" => huge}},
            {"suggest_effects", %{"id" => huge, "instruction" => "echo"}}
          ] do
        assert error_text(tool, arguments) == "id is too large to be an id"
      end

      assert error_text("get_recording", %{"id" => 9_223_372_036_854_775_807}) =~
               "no recording has id"
    end

    test "must not include anything else" do
      assert error_text("get_recording", %{"id" => 1, "format" => "wav", "all" => true}) ==
               "unknown argument: all, format"
    end
  end
end

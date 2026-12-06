defmodule TimbreWeb.EffectControllerTest do
  use TimbreWeb.ConnCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings
  alias Timbre.Suggestions

  setup %{conn: conn} do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, conn: put_req_header(conn, "accept", "application/json"), recording: recording}
  end

  defp suggest(conn, recording, instruction),
    do: post(conn, ~p"/api/recordings/#{recording}/effects/suggest", %{instruction: instruction})

  describe "POST /api/recordings/:id/effects/suggest" do
    test "returns the plan", %{conn: conn, recording: rec} do
      assert %{"data" => data} = json_response(suggest(conn, rec, "less hiss, some echo"), 200)

      assert Map.drop(data, ["id", "usage"]) == %{
               "steps" => [
                 %{"effect" => "low_pass", "params" => %{"cutoff_hz" => 7000}},
                 %{
                   "effect" => "echo",
                   "params" => %{"delay_ms" => 250, "feedback" => 0.3, "mix" => 0.25}
                 },
                 %{"effect" => "normalize", "params" => %{"target_peak" => 0.95}}
               ],
               "skipped" => [],
               "note" => "Set a low-pass filter, a light echo and normalize."
             }
    end

    test "returns the run's id and what it cost", %{conn: conn, recording: rec} do
      assert %{"data" => %{"id" => id, "usage" => usage}} =
               json_response(suggest(conn, rec, "less hiss, some echo"), 200)

      # Three tool calls and the closing sentence, at the fake's fixed price.
      assert %{"turns" => 4, "prompt_tokens" => 400, "completion_tokens" => 40} = usage
      assert usage["duration_ms"] >= 0

      logged = Suggestions.get_suggestion!(id)
      assert logged.recording_id == rec.id
      assert logged.instruction == "less hiss, some echo"
      assert logged.outcome == "ok"
      assert logged.model == "fake-model"
      assert logged.turns == 4
      assert [%{"effect" => "low_pass"} | _] = logged.plan["steps"]
    end

    test "logs a failed model call with what it spent first", %{conn: conn, recording: rec} do
      assert json_response(suggest(conn, rec, "fails midway"), 502)

      assert [logged] = Suggestions.list_suggestions()
      assert logged.outcome == "failed"
      assert logged.error == "provider returned 500: internal error"
      assert logged.plan == nil
      assert logged.turns == 1
    end

    test "does not log an instruction that never reached the model", %{conn: conn, recording: rec} do
      assert json_response(suggest(conn, rec, "   "), 422)
      assert Suggestions.list_suggestions() == []
    end

    test "reports calls it could not use", %{conn: conn, recording: rec} do
      assert %{"data" => %{"steps" => [_], "skipped" => skipped}} =
               json_response(suggest(conn, rec, "garbage"), 200)

      assert %{"effect" => "delete_recording", "reason" => ~s(unknown effect "delete_recording")} in skipped
    end

    test "a missing instruction is a 422 on that field", %{conn: conn, recording: rec} do
      conn = post(conn, ~p"/api/recordings/#{rec}/effects/suggest", %{})

      assert json_response(conn, 422) ==
               %{"errors" => %{"instruction" => ["describe the sound you want"]}}
    end

    test "a failed model call is a 502 with the reason", %{conn: conn, recording: rec} do
      assert json_response(suggest(conn, rec, "unreachable"), 502) ==
               %{"errors" => %{"detail" => "provider returned 503: overloaded"}}
    end

    test "unknown ids are 404", %{conn: conn} do
      assert_error_sent 404, fn ->
        post(conn, ~p"/api/recordings/999999/effects/suggest", %{instruction: "echo"})
      end
    end
  end

  describe "POST /api/recordings/:id/effects/apply" do
    defp apply_effects(conn, recording, body),
      do: post(conn, ~p"/api/recordings/#{recording}/effects/apply", body)

    @steps [%{effect: "normalize", params: %{target_peak: 0.9}}]

    test "saves the processed clip as a new recording", %{conn: conn, recording: rec} do
      conn = apply_effects(conn, rec, %{steps: @steps})

      assert %{"data" => data} = json_response(conn, 201)
      assert data["id"] != rec.id
      assert data["title"] == "#{rec.title} (effects)"
      assert data["duration_ms"] == rec.duration_ms
      assert get_resp_header(conn, "location") == ["/api/recordings/#{data["id"]}"]

      assert <<"RIFF", _::binary>> = Recordings.get_recording!(data["id"]).data
      assert Recordings.get_recording!(rec.id).data == rec.data
    end

    test "takes a title", %{conn: conn, recording: rec} do
      conn = apply_effects(conn, rec, %{steps: @steps, title: "louder"})
      assert %{"data" => %{"title" => "louder"}} = json_response(conn, 201)
    end

    test "applies a suggested plan as it was returned", %{conn: conn, recording: rec} do
      %{"data" => %{"steps" => steps}} =
        json_response(suggest(conn, rec, "less hiss, some echo"), 200)

      assert json_response(apply_effects(conn, rec, %{steps: steps}), 201)
    end

    test "unusable steps or title are a 422 with the reason", %{conn: conn, recording: rec} do
      for {body, reason} <- [
            {%{}, "steps must be a list with at least one effect"},
            {%{steps: []}, "steps must be a list with at least one effect"},
            {%{steps: [%{effect: "reverb", params: %{}}]}, ~s(unknown effect "reverb")},
            {%{steps: @steps, title: "  "}, "title must not be empty"}
          ] do
        assert json_response(apply_effects(conn, rec, body), 422) ==
                 %{"errors" => %{"detail" => reason}}
      end

      assert length(Recordings.list_recordings()) == 1
    end

    test "unknown ids are 404", %{conn: conn} do
      assert_error_sent 404, fn ->
        post(conn, ~p"/api/recordings/999999/effects/apply", %{steps: @steps})
      end
    end

    test "is a 503 when the effects command is not installed", %{conn: conn, recording: rec} do
      original = Application.fetch_env!(:timbre, Timbre.Effects)
      Application.put_env(:timbre, Timbre.Effects, binary: "/nonexistent/timbre-fx")
      on_exit(fn -> Application.put_env(:timbre, Timbre.Effects, original) end)

      assert json_response(apply_effects(conn, rec, %{steps: @steps}), 503) ==
               %{"errors" => %{"detail" => "effects are not available on this server"}}
    end
  end
end

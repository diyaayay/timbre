defmodule TimbreWeb.EffectControllerTest do
  use TimbreWeb.ConnCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings

  setup %{conn: conn} do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, conn: put_req_header(conn, "accept", "application/json"), recording: recording}
  end

  defp suggest(conn, recording, instruction),
    do: post(conn, ~p"/api/recordings/#{recording}/effects/suggest", %{instruction: instruction})

  describe "POST /api/recordings/:id/effects/suggest" do
    test "returns the plan", %{conn: conn, recording: rec} do
      assert %{"data" => data} = json_response(suggest(conn, rec, "less hiss, some echo"), 200)

      assert data == %{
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
end

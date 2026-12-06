defmodule TimbreWeb.SuggestionControllerTest do
  use TimbreWeb.ConnCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings
  alias Timbre.Suggestions

  setup %{conn: conn} do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    conn = put_req_header(conn, "accept", "application/json")

    %{"data" => %{"id" => id}} =
      conn
      |> post(~p"/api/recordings/#{recording}/effects/suggest", %{instruction: "some echo"})
      |> json_response(200)

    {:ok, conn: conn, id: id}
  end

  describe "GET /api/suggestions/summary" do
    test "returns totals and no request text", %{conn: conn, id: id} do
      put(conn, ~p"/api/suggestions/#{id}/rating", %{rating: "up"})
      conn = get(conn, ~p"/api/suggestions/summary")

      assert %{"data" => data} = json_response(conn, 200)
      assert %{"runs" => 1, "failed" => 0, "up" => 1, "down" => 0, "avg_turns" => 4.0} = data
      refute conn.resp_body =~ "some echo"
    end
  end

  describe "PUT /api/suggestions/:id/rating" do
    test "rates the suggestion", %{conn: conn, id: id} do
      conn = put(conn, ~p"/api/suggestions/#{id}/rating", %{rating: "down"})

      assert json_response(conn, 200) == %{"data" => %{"id" => id, "rating" => "down"}}
      assert Suggestions.get_suggestion!(id).rating == "down"
    end

    test "can be changed", %{conn: conn, id: id} do
      put(conn, ~p"/api/suggestions/#{id}/rating", %{rating: "down"})
      conn = put(conn, ~p"/api/suggestions/#{id}/rating", %{rating: "up"})

      assert %{"data" => %{"rating" => "up"}} = json_response(conn, 200)
    end

    test "anything but up or down is a 422 on that field", %{conn: conn, id: id} do
      for body <- [%{rating: "meh"}, %{}] do
        conn = put(conn, ~p"/api/suggestions/#{id}/rating", body)
        assert %{"errors" => %{"rating" => [_]}} = json_response(conn, 422)
      end

      assert Suggestions.get_suggestion!(id).rating == nil
    end

    test "cannot change anything else about the run", %{conn: conn, id: id} do
      put(conn, ~p"/api/suggestions/#{id}/rating", %{rating: "up", instruction: "x", turns: 99})

      logged = Suggestions.get_suggestion!(id)
      assert logged.instruction == "some echo"
      assert logged.turns == 4
    end

    test "unknown ids are 404", %{conn: conn} do
      assert_error_sent 404, fn ->
        put(conn, ~p"/api/suggestions/999999/rating", %{rating: "up"})
      end
    end
  end
end

defmodule TimbreWeb.SessionControllerTest do
  use TimbreWeb.ConnCase, async: false

  test "POST /api/sessions creates an open session", %{conn: conn} do
    conn = post(conn, ~p"/api/sessions")

    assert %{"data" => %{"slug" => slug, "status" => "open", "recording_id" => nil}} =
             json_response(conn, 201)

    assert String.length(slug) == 10
  end

  test "GET /api/sessions/:slug shows it, 404 otherwise", %{conn: conn} do
    %{"data" => %{"slug" => slug}} = json_response(post(conn, ~p"/api/sessions"), 201)

    assert %{"data" => %{"slug" => ^slug}} =
             json_response(get(conn, ~p"/api/sessions/#{slug}"), 200)

    assert_error_sent 404, fn -> get(conn, ~p"/api/sessions/nope") end
  end
end

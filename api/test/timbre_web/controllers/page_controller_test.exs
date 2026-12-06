defmodule TimbreWeb.PageControllerTest do
  use TimbreWeb.ConnCase, async: false

  test "unknown API paths are JSON 404s, not the web app", %{conn: conn} do
    conn = get(conn, "/api/does-not-exist")
    assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
  end

  test "non-API paths fall through to the web app route", %{conn: conn} do
    # No web build is copied into priv/static in test, so the controller
    # explains that instead of serving index.html.
    for path <- ["/", "/some/client/route"] do
      conn = get(conn, path)
      assert conn.status == 404
      assert conn.resp_body =~ "No web build"
    end
  end

  test "health probes still answer before the catch-all", %{conn: conn} do
    assert %{"status" => "ok", "transcription" => transcription, "assistant" => assistant} =
             json_response(get(conn, "/healthz"), 200)

    assert is_boolean(transcription)
    assert is_boolean(assistant)
  end
end

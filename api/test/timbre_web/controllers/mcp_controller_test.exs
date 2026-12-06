defmodule TimbreWeb.MCPControllerTest do
  use TimbreWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Timbre.WavFixtures
  alias Timbre.Recordings

  setup %{conn: conn} do
    conn =
      conn
      |> put_req_header("accept", "application/json, text/event-stream")
      |> put_req_header("content-type", "application/json")

    {:ok, conn: conn}
  end

  defp rpc(conn, method, params \\ nil, id \\ 1) do
    message = %{jsonrpc: "2.0", id: id, method: method}
    message = if params, do: Map.put(message, :params, params), else: message
    post(conn, ~p"/mcp", Jason.encode!(message))
  end

  describe "a session as a client runs it" do
    test "handshake, list the tools, call one", %{conn: conn} do
      {:ok, _} = Recordings.create_recording(%{"title" => "take", "data" => one_second_wav()})

      initialize =
        rpc(conn, "initialize", %{
          protocolVersion: "2025-11-25",
          capabilities: %{},
          clientInfo: %{name: "test-client", version: "1.0.0"}
        })

      assert %{"id" => 1, "result" => %{"protocolVersion" => "2025-11-25", "serverInfo" => _}} =
               json_response(initialize, 200)

      conn = put_req_header(conn, "mcp-protocol-version", "2025-11-25")

      initialized =
        post(conn, ~p"/mcp", ~s({"jsonrpc":"2.0","method":"notifications/initialized"}))

      assert response(initialized, 202) == ""

      assert %{"result" => %{"tools" => [_, _, _, _, _]}} =
               json_response(rpc(conn, "tools/list", nil, 2), 200)

      called = rpc(conn, "tools/call", %{name: "list_recordings", arguments: %{}}, 3)

      assert %{"id" => 3, "result" => %{"isError" => false, "structuredContent" => structured}} =
               json_response(called, 200)

      assert [%{"title" => "take"}] = structured["recordings"]
    end
  end

  describe "POST /mcp" do
    test "answers a request in JSON", %{conn: conn} do
      conn = rpc(conn, "ping", nil, "abc")

      assert json_response(conn, 200) == %{"jsonrpc" => "2.0", "id" => "abc", "result" => %{}}
      assert [content_type] = get_resp_header(conn, "content-type")
      assert content_type =~ "application/json"
    end

    test "accepts a notification or a client response with 202 and no body", %{conn: conn} do
      for body <- [
            ~s({"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}),
            ~s({"jsonrpc":"2.0","id":4,"result":{}})
          ] do
        assert conn |> post(~p"/mcp", body) |> response(202) == ""
      end
    end

    test "an error in the protocol is a 200 carrying a JSON-RPC error", %{conn: conn} do
      assert %{"id" => 1, "error" => %{"code" => -32_601}} =
               json_response(rpc(conn, "resources/list"), 200)

      assert %{"error" => %{"code" => -32_602, "message" => "Unknown tool: nope"}} =
               json_response(rpc(conn, "tools/call", %{name: "nope"}), 200)
    end

    test "a body that is not one JSON-RPC message is a 400 with the reason", %{conn: conn} do
      for {body, reason} <- [
            {~s([{"jsonrpc":"2.0","id":1,"method":"ping"}]), "batches are not supported"},
            {~s({"id":1,"method":"ping"}), "not a JSON-RPC 2.0 message"},
            {~s({"jsonrpc":"2.0","id":null,"method":"ping"}),
             "id must be a string or an integer"},
            {~s({}), "not a JSON-RPC 2.0 message"}
          ] do
        assert %{"id" => nil, "error" => %{"code" => -32_600, "message" => ^reason}} =
                 conn |> post(~p"/mcp", body) |> json_response(400)
      end
    end

    test "a body that is not JSON at all is a 400", %{conn: conn} do
      assert_error_sent 400, fn -> post(conn, ~p"/mcp", "{not json") end

      plain = conn |> put_req_header("content-type", "text/plain") |> post(~p"/mcp", "ping")
      assert %{"error" => %{"code" => -32_600}} = json_response(plain, 400)
    end

    test "a tool that raises still answers the request, without the detail", %{conn: conn} do
      original = Application.fetch_env!(:timbre, Timbre.Assistant)
      Application.put_env(:timbre, Timbre.Assistant, provider: __MODULE__.NoSuchProvider)
      on_exit(fn -> Application.put_env(:timbre, Timbre.Assistant, original) end)

      arguments = %{id: 1, instruction: "echo"}

      log =
        capture_log(fn ->
          conn = rpc(conn, "tools/call", %{name: "suggest_effects", arguments: arguments}, 7)

          assert json_response(conn, 500) == %{
                   "jsonrpc" => "2.0",
                   "id" => 7,
                   "error" => %{"code" => -32_603, "message" => "Internal error"}
                 }
        end)

      assert log =~ "NoSuchProvider"
    end
  end

  describe "rate limits" do
    setup do
      original = Application.fetch_env!(:timbre, Timbre.RateLimit)
      on_exit(fn -> Application.put_env(:timbre, Timbre.RateLimit, original) end)

      # Hour-long windows, so a test cannot straddle the end of one.
      limits = [per_client: {1, 3_600_000}, total: {10_000, 60_000}]

      Application.put_env(
        :timbre,
        Timbre.RateLimit,
        Keyword.merge(original, suggest: limits, transcribe: limits)
      )

      {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
      {:ok, recording: recording}
    end

    defp from(conn, ip), do: put_req_header(conn, "x-forwarded-for", ip)
    defp unique_ip, do: "203.0.113.#{System.unique_integer([:positive])}"

    defp call_tool(conn, name, arguments) do
      conn
      |> rpc("tools/call", %{name: name, arguments: arguments})
      |> json_response(200)
      |> Map.fetch!("result")
    end

    test "the tools that call a model are limited per client", %{conn: conn, recording: rec} do
      conn = from(conn, unique_ip())
      arguments = %{id: rec.id, instruction: "some echo"}

      assert %{"isError" => false} = call_tool(conn, "suggest_effects", arguments)

      assert %{"isError" => true, "content" => [%{"text" => text}]} =
               call_tool(conn, "suggest_effects", arguments)

      assert text =~ ~r/^too many requests, try again in \d+ (seconds|minutes)$/

      other = from(conn, unique_ip())
      assert %{"isError" => false} = call_tool(other, "suggest_effects", arguments)
    end

    test "an agent and the web route draw on the same allowance", %{conn: conn, recording: rec} do
      conn = from(conn, unique_ip())

      assert conn
             |> post(
               ~p"/api/recordings/#{rec}/effects/suggest",
               Jason.encode!(%{instruction: "echo"})
             )
             |> json_response(200)

      assert %{"isError" => true} =
               call_tool(conn, "suggest_effects", %{id: rec.id, instruction: "echo"})
    end

    test "transcription is limited too", %{conn: conn, recording: rec} do
      conn = from(conn, unique_ip())

      assert %{"isError" => false} = call_tool(conn, "transcribe_recording", %{id: rec.id})
      await_background_jobs()
      assert %{"isError" => true} = call_tool(conn, "transcribe_recording", %{id: rec.id})
    end

    test "a call refused for its arguments does not count", %{conn: conn, recording: rec} do
      conn = from(conn, unique_ip())

      for _ <- 1..3 do
        assert %{"isError" => true} = call_tool(conn, "suggest_effects", %{id: rec.id})
      end

      assert %{"isError" => false} =
               call_tool(conn, "suggest_effects", %{id: rec.id, instruction: "echo"})
    end

    test "applying effects is limited too", %{conn: conn, recording: rec} do
      original = Application.fetch_env!(:timbre, Timbre.RateLimit)
      limits = [per_client: {1, 3_600_000}, total: {10_000, 60_000}]
      Application.put_env(:timbre, Timbre.RateLimit, Keyword.put(original, :apply, limits))

      conn = from(conn, unique_ip())
      arguments = %{id: rec.id, steps: [%{effect: "normalize", params: %{target_peak: 0.9}}]}

      assert %{"isError" => false} = call_tool(conn, "apply_effects", arguments)
      assert %{"isError" => true} = call_tool(conn, "apply_effects", arguments)
    end

    test "the tools that only read are not limited", %{conn: conn, recording: rec} do
      conn = from(conn, unique_ip())

      for _ <- 1..5 do
        assert %{"isError" => false} = call_tool(conn, "list_recordings", %{})
        assert %{"isError" => false} = call_tool(conn, "get_recording", %{id: rec.id})
      end
    end
  end

  describe "with an API key configured" do
    setup do
      Application.put_env(:timbre, :mcp_api_key, "test-key-for-mcp")
      on_exit(fn -> Application.delete_env(:timbre, :mcp_api_key) end)
    end

    test "a request with the key is served", %{conn: conn} do
      conn = conn |> put_req_header("authorization", "Bearer test-key-for-mcp") |> rpc("ping")
      assert json_response(conn, 200) == %{"jsonrpc" => "2.0", "id" => 1, "result" => %{}}
    end

    test "a request without it, or with another, is a 401 that asks for one", %{conn: conn} do
      for headers <- [
            [],
            [{"authorization", "Bearer wrong-key"}],
            [{"authorization", "Bearer "}],
            [{"authorization", "test-key-for-mcp"}],
            [{"authorization", "Basic dGVzdDp0ZXN0"}]
          ] do
        conn = Enum.reduce(headers, conn, fn {k, v}, acc -> put_req_header(acc, k, v) end)
        conn = rpc(conn, "tools/list")

        assert %{"error" => %{"message" => "A valid API key is required"}} =
                 json_response(conn, 401)

        assert get_resp_header(conn, "www-authenticate") == ["Bearer"]
        refute conn.resp_body =~ "test-key-for-mcp"
      end
    end

    test "the key guards every method, and nothing but /mcp", %{conn: conn} do
      assert json_response(get(conn, ~p"/mcp"), 401)
      assert json_response(get(conn, ~p"/api/recordings"), 200)
    end
  end

  describe "without an API key configured" do
    test "an empty value counts as none", %{conn: conn} do
      Application.put_env(:timbre, :mcp_api_key, "")
      on_exit(fn -> Application.delete_env(:timbre, :mcp_api_key) end)

      assert json_response(rpc(conn, "ping"), 200)
    end
  end

  describe "other methods" do
    test "are 405 with the method that is allowed", %{conn: conn} do
      for request <- [&get/2, &delete/2, &put/2] do
        conn = request.(conn, ~p"/mcp")

        assert %{"error" => %{"message" => "use POST"}} = json_response(conn, 405)
        assert get_resp_header(conn, "allow") == ["POST"]
      end
    end
  end

  describe "the Origin header" do
    test "is not required", %{conn: conn} do
      assert json_response(rpc(conn, "ping"), 200)
    end

    test "may name this server or the local machine", %{conn: conn} do
      for origin <- ["http://localhost", "http://localhost:6274", "http://127.0.0.1:5173"] do
        assert conn |> put_req_header("origin", origin) |> rpc("ping") |> json_response(200)
      end
    end

    test "is refused when it names another site", %{conn: conn} do
      for origin <- ["https://evil.example", "http://localhost.evil.example", "null"] do
        conn = conn |> put_req_header("origin", origin) |> rpc("ping")

        assert %{"error" => %{"message" => "Origin not allowed"}} = json_response(conn, 403)
      end
    end
  end

  describe "origin_allowed?/2" do
    alias TimbreWeb.MCPController

    @allowed ["//app.example", "https://secure.example", "https://*.platform.example"]

    test "matches a host with any scheme and port when the entry names none" do
      assert MCPController.origin_allowed?("http://app.example", @allowed)
      assert MCPController.origin_allowed?("https://app.example:8443", @allowed)
    end

    test "holds to the scheme when the entry names one" do
      assert MCPController.origin_allowed?("https://secure.example", @allowed)
      refute MCPController.origin_allowed?("http://secure.example", @allowed)
    end

    test "a wildcard covers subdomains and nothing that merely ends the same" do
      assert MCPController.origin_allowed?("https://timbre-ab12.platform.example", @allowed)
      refute MCPController.origin_allowed?("https://platform.example", @allowed)
      refute MCPController.origin_allowed?("https://evilplatform.example", @allowed)
      refute MCPController.origin_allowed?("https://platform.example.evil.test", @allowed)
    end

    test "refuses another host and anything that is not an origin" do
      refute MCPController.origin_allowed?("https://app.example.evil.test", @allowed)
      refute MCPController.origin_allowed?("null", @allowed)
      refute MCPController.origin_allowed?("", @allowed)
      refute MCPController.origin_allowed?("https://app.example", [])
    end
  end

  describe "the MCP-Protocol-Version header" do
    test "is not required, for clients that predate it", %{conn: conn} do
      assert json_response(rpc(conn, "tools/list"), 200)
    end

    test "may name any revision the server speaks", %{conn: conn} do
      for version <- Timbre.MCP.Server.versions() do
        conn = conn |> put_req_header("mcp-protocol-version", version) |> rpc("ping")
        assert json_response(conn, 200)
      end
    end

    test "is a 400 naming the supported revisions when it is unknown", %{conn: conn} do
      conn = conn |> put_req_header("mcp-protocol-version", "1999-01-01") |> rpc("ping")

      assert %{"error" => %{"message" => "Unsupported protocol version", "data" => data}} =
               json_response(conn, 400)

      assert data == %{"supported" => ["2025-11-25", "2025-06-18"], "requested" => "1999-01-01"}
    end
  end

  test "the page and the API are still served beside it", %{conn: conn} do
    assert json_response(get(conn, ~p"/api/recordings"), 200) == %{"data" => []}
  end
end

defmodule Timbre.MCP.ServerTest do
  # tools/call reads the database.
  use Timbre.DataCase, async: false

  alias Timbre.MCP.Server

  # Through the JSON a client would send and receive, so the shapes checked
  # are the ones on the wire.
  defp call(method, params \\ nil, id \\ 1) do
    message = %{"jsonrpc" => "2.0", "id" => id, "method" => method}
    message = if params, do: Map.put(message, "params", params), else: message

    {:reply, reply} = message |> Timbre.MCP.JsonRpc.parse() |> Server.handle()
    reply |> Jason.encode!() |> Jason.decode!()
  end

  defp initialize(version) do
    call("initialize", %{
      "protocolVersion" => version,
      "capabilities" => %{},
      "clientInfo" => %{"name" => "test-client", "version" => "1.0.0"}
    })
  end

  describe "initialize" do
    test "says what the server is and that it offers tools" do
      assert %{"jsonrpc" => "2.0", "id" => 1, "result" => result} = initialize("2025-11-25")

      assert result["protocolVersion"] == "2025-11-25"
      assert result["capabilities"] == %{"tools" => %{"listChanged" => false}}

      assert %{"name" => "timbre", "title" => "Timbre", "version" => version} =
               result["serverInfo"]

      assert version =~ ~r/^\d+\.\d+\.\d+/
      assert result["instructions"] =~ "list_recordings"
    end

    test "echoes an older version it speaks" do
      assert initialize("2025-06-18")["result"]["protocolVersion"] == "2025-06-18"
    end

    test "answers with its newest version when the client's is unknown or missing" do
      assert initialize("1999-01-01")["result"]["protocolVersion"] == "2025-11-25"
      assert call("initialize", %{})["result"]["protocolVersion"] == "2025-11-25"
    end
  end

  describe "ping" do
    test "answers with an empty result and the request's id" do
      assert call("ping", nil, "abc") == %{"jsonrpc" => "2.0", "id" => "abc", "result" => %{}}
    end
  end

  describe "tools/list" do
    test "returns every tool on one page" do
      assert %{"result" => %{"tools" => tools} = result} = call("tools/list")

      assert Enum.map(tools, & &1["name"]) ==
               ~w(list_recordings get_recording transcribe_recording suggest_effects apply_effects)

      assert %{"inputSchema" => %{"type" => "object"}, "description" => _} = hd(tools)
      refute Map.has_key?(result, "nextCursor")
    end

    test "refuses a cursor, since it never issues one" do
      assert %{"error" => %{"code" => -32_602, "message" => "Unknown cursor"}} =
               call("tools/list", %{"cursor" => "page-2"})
    end
  end

  describe "tools/call" do
    test "runs the tool and returns its result" do
      assert %{"id" => 1, "result" => result} = call("tools/call", %{"name" => "list_recordings"})

      assert %{"isError" => false, "structuredContent" => %{"recordings" => _}} = result
    end

    test "a failed call is a result, not a protocol error" do
      assert %{
               "result" => %{
                 "isError" => true,
                 "content" => [%{"text" => "missing argument: id"}]
               }
             } =
               call("tools/call", %{"name" => "get_recording", "arguments" => %{}})
    end

    test "an unknown tool is an invalid-params error" do
      assert %{"error" => %{"code" => -32_602, "message" => "Unknown tool: delete_recording"}} =
               call("tools/call", %{"name" => "delete_recording", "arguments" => %{}})
    end

    test "a call without a tool name is an invalid-params error" do
      for params <- [%{}, %{"name" => 5}, %{"arguments" => %{}}] do
        assert %{"error" => %{"code" => -32_602}} = call("tools/call", params)
      end
    end
  end

  describe "anything else" do
    test "an unknown method is a method-not-found error with the request's id" do
      assert call("resources/list", nil, 9) == %{
               "jsonrpc" => "2.0",
               "id" => 9,
               "error" => %{"code" => -32_601, "message" => "Method not found: resources/list"}
             }
    end

    test "notifications and client responses are not answered" do
      assert Server.handle({:notification, %{method: "notifications/initialized", params: %{}}}) ==
               :noreply

      assert Server.handle({:notification, %{method: "made/up", params: %{}}}) == :noreply
      assert Server.handle(:response) == :noreply
    end
  end
end

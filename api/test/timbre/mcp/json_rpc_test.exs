defmodule Timbre.MCP.JsonRpcTest do
  use ExUnit.Case, async: true

  alias Timbre.MCP.JsonRpc

  describe "parse/1" do
    test "a message with an id and a method is a request" do
      message = %{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/list"}
      assert JsonRpc.parse(message) == {:request, %{id: 1, method: "tools/list", params: %{}}}

      message = %{
        "jsonrpc" => "2.0",
        "id" => "abc",
        "method" => "tools/call",
        "params" => %{"name" => "list_recordings"}
      }

      assert JsonRpc.parse(message) ==
               {:request,
                %{id: "abc", method: "tools/call", params: %{"name" => "list_recordings"}}}
    end

    test "a message with a method and no id is a notification" do
      message = %{"jsonrpc" => "2.0", "method" => "notifications/initialized"}

      assert JsonRpc.parse(message) ==
               {:notification, %{method: "notifications/initialized", params: %{}}}
    end

    test "a message with a result or an error and no method is a response" do
      assert JsonRpc.parse(%{"jsonrpc" => "2.0", "id" => 1, "result" => %{}}) == :response
      assert JsonRpc.parse(%{"jsonrpc" => "2.0", "id" => 1, "error" => %{}}) == :response
    end

    test "an id that is null, a float or an object is refused" do
      for id <- [nil, 1.5, %{}, [1]] do
        message = %{"jsonrpc" => "2.0", "id" => id, "method" => "ping"}

        assert {:error, %{id: nil, error: %{code: -32_600, message: reason}}} =
                 JsonRpc.parse(message)

        assert reason =~ "id must be"
      end
    end

    test "params that are not an object are refused, with the request's id" do
      message = %{"jsonrpc" => "2.0", "id" => 7, "method" => "tools/call", "params" => [1, 2]}

      assert {:error, %{id: 7, error: %{code: -32_600, message: "params must be an object"}}} =
               JsonRpc.parse(message)
    end

    test "a batch is refused" do
      batch = [%{"jsonrpc" => "2.0", "id" => 1, "method" => "ping"}]

      assert {:error, %{id: nil, error: %{code: -32_600, message: "batches are not supported"}}} =
               JsonRpc.parse(batch)
    end

    test "anything else is not a JSON-RPC message" do
      for bad <- [
            %{},
            %{"id" => 1, "method" => "ping"},
            %{"jsonrpc" => "1.0", "id" => 1, "method" => "ping"},
            %{"jsonrpc" => "2.0", "id" => 1, "method" => 5},
            %{"jsonrpc" => "2.0", "id" => 1},
            "ping",
            nil
          ] do
        assert {:error, %{id: nil, error: %{code: -32_600}}} = JsonRpc.parse(bad)
      end
    end
  end

  describe "result/2 and error/4" do
    test "build replies that encode as JSON-RPC" do
      assert JsonRpc.result(3, %{tools: []}) |> Jason.encode!() |> Jason.decode!() ==
               %{"jsonrpc" => "2.0", "id" => 3, "result" => %{"tools" => []}}

      assert JsonRpc.error(3, :method_not_found, "Method not found") ==
               %{jsonrpc: "2.0", id: 3, error: %{code: -32_601, message: "Method not found"}}
    end

    test "name the standard codes and pass a protocol's own through" do
      codes =
        for name <-
              [:parse_error, :invalid_request, :method_not_found, :invalid_params] ++
                [:internal_error, -32_022],
            do: JsonRpc.error(nil, name, "x").error.code

      assert codes == [-32_700, -32_600, -32_601, -32_602, -32_603, -32_022]
    end

    test "include data only when there is some" do
      assert JsonRpc.error(1, :invalid_params, "x", %{supported: ["a"]}).error.data ==
               %{supported: ["a"]}

      refute Map.has_key?(JsonRpc.error(1, :invalid_params, "x").error, :data)
    end
  end
end

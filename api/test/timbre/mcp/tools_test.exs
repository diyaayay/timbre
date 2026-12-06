defmodule Timbre.MCP.ToolsTest do
  use ExUnit.Case, async: true

  alias Timbre.MCP.Tools

  test "lists the tools in a fixed order" do
    assert Enum.map(Tools.list(), & &1.name) ==
             ~w(list_recordings get_recording transcribe_recording suggest_effects)
  end

  test "every tool has what the protocol requires and a closed object schema" do
    for tool <- Tools.list() do
      # The protocol's naming guidance: letters, digits, underscore, dash, dot.
      assert tool.name =~ ~r/^[A-Za-z0-9_.-]{1,64}$/
      assert tool.title != ""
      assert String.length(tool.description) > 40

      schema = tool.inputSchema
      assert schema.type == "object"
      assert schema.additionalProperties == false

      properties = Map.get(schema, :properties, %{})
      required = Map.get(schema, :required, [])

      assert Enum.sort(required) ==
               properties |> Map.keys() |> Enum.map(&to_string/1) |> Enum.sort()

      for {_name, property} <- properties do
        assert property.type in ["integer", "string"]
        assert property.description != ""
      end
    end
  end

  test "marks only the tool that writes as not read-only" do
    writers = for tool <- Tools.list(), not tool.annotations.readOnlyHint, do: tool.name
    assert writers == ["transcribe_recording"]
  end

  test "marks the tools that call an outside model as open-world" do
    open = for tool <- Tools.list(), tool.annotations.openWorldHint, do: tool.name
    assert open == ["transcribe_recording", "suggest_effects"]
  end

  test "encodes to JSON, which is how it is sent" do
    assert {:ok, _} = Jason.encode(Tools.list())
  end

  test "known?/1" do
    assert Tools.known?("get_recording")
    refute Tools.known?("delete_recording")
    refute Tools.known?(nil)
  end
end

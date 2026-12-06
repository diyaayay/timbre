defmodule Timbre.MCP.Server do
  @moduledoc """
  The Model Context Protocol server: one parsed JSON-RPC message in, the
  reply out. It knows nothing about HTTP, so the protocol is tested without
  a connection and the transport stays a thin layer over it.

  The server keeps no state between messages. `initialize` answers with
  what the server is and can do, and every later request stands alone.
  """

  alias Timbre.MCP.JsonRpc
  alias Timbre.MCP.ToolCall
  alias Timbre.MCP.Tools

  # Newest first. The revisions differ in ways a tools-only server that
  # answers in plain JSON does not touch.
  @versions ["2025-11-25", "2025-06-18"]

  @instructions """
  Timbre is a voice recorder. Use list_recordings to find a recording, \
  get_recording to read its transcript and summary, transcribe_recording to \
  create them, suggest_effects to turn a described sound into effect \
  settings, and apply_effects to apply settings and save the result as a new \
  recording. No tool returns audio or alters the audio of a recording that \
  exists.\
  """

  @doc "The protocol revisions this server speaks, newest first."
  def versions, do: @versions

  @doc """
  Handle one message as `Timbre.MCP.JsonRpc.parse/1` classified it. Returns
  `{:reply, message}` for a request and `:noreply` for anything that expects
  no answer. `opts[:client]` identifies the caller for rate limiting.
  """
  def handle(message, opts \\ [])

  def handle({:request, %{id: id, method: method, params: params}}, opts) do
    {:reply, request(method, params, id, opts)}
  end

  # Notifications are never answered, known or not; a response from the
  # client would answer a question this server does not ask.
  def handle({:notification, _}, _opts), do: :noreply
  def handle(:response, _opts), do: :noreply

  defp request("initialize", params, id, _opts) do
    JsonRpc.result(id, %{
      protocolVersion: negotiate(params["protocolVersion"]),
      capabilities: %{tools: %{listChanged: false}},
      serverInfo: %{
        name: "timbre",
        title: "Timbre",
        version: to_string(Application.spec(:timbre, :vsn))
      },
      instructions: @instructions
    })
  end

  defp request("ping", _params, id, _opts), do: JsonRpc.result(id, %{})

  # The list is short and fixed, so there is one page and no cursor is ever
  # issued; a request that carries one did not get it from this server.
  defp request("tools/list", %{"cursor" => _}, id, _opts),
    do: JsonRpc.error(id, :invalid_params, "Unknown cursor")

  defp request("tools/list", _params, id, _opts), do: JsonRpc.result(id, %{tools: Tools.list()})

  defp request("tools/call", %{"name" => name} = params, id, opts) when is_binary(name) do
    case ToolCall.run(name, Map.get(params, "arguments", %{}), opts) do
      {:ok, result} -> JsonRpc.result(id, result)
      {:error, :unknown_tool} -> JsonRpc.error(id, :invalid_params, "Unknown tool: #{name}")
    end
  end

  defp request("tools/call", _params, id, _opts),
    do: JsonRpc.error(id, :invalid_params, "tools/call needs the tool's name")

  defp request(method, _params, id, _opts),
    do: JsonRpc.error(id, :method_not_found, "Method not found: #{method}")

  # The client's version if this server speaks it, otherwise this server's
  # newest; the client then decides whether it can continue.
  defp negotiate(requested) when requested in @versions, do: requested
  defp negotiate(_), do: hd(@versions)
end

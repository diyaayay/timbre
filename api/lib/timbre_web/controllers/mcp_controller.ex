defmodule TimbreWeb.MCPController do
  @moduledoc """
  The Model Context Protocol over HTTP: one endpoint that takes one JSON-RPC
  message per POST and answers in plain JSON.

  This is the protocol's Streamable HTTP transport without the streaming.
  The server never sends a message of its own accord, so there is no event
  stream to open and no session to keep: a request gets its reply in the
  response body, and a notification gets 202 and nothing else.
  """
  use TimbreWeb, :controller
  require Logger

  alias Timbre.MCP.JsonRpc
  alias Timbre.MCP.Server
  alias TimbreWeb.Plugs.RateLimit

  plug :check_origin
  plug :check_api_key
  plug :check_protocol_version

  def handle(conn, _params) do
    case JsonRpc.parse(message(conn)) do
      {:error, reply} ->
        conn |> put_status(:bad_request) |> json(reply)

      {:request, request} = parsed ->
        reply(conn, parsed, request.id)

      # A notification or a response: accepted, and never answered.
      _other ->
        send_resp(conn, :accepted, "")
    end
  end

  # There is no event stream to GET and no session to DELETE.
  def method_not_allowed(conn, _params) do
    conn
    |> put_resp_header("allow", "POST")
    |> put_status(:method_not_allowed)
    |> json(JsonRpc.error(nil, :invalid_request, "use POST"))
  end

  # A JSON array arrives under "_json"; anything that was not JSON arrives
  # as an empty map. Both are for the parser to refuse.
  defp message(%{body_params: %{"_json" => list}}), do: list
  defp message(%{body_params: body}), do: body

  # A tool that raises must not take the reply with it: the client is owed
  # an answer to its request id, and the detail belongs in the log.
  defp reply(conn, parsed, id) do
    {:reply, reply} = Server.handle(parsed, client: RateLimit.client_ip(conn))
    json(conn, reply)
  rescue
    exception ->
      Logger.error(Exception.format(:error, exception, __STACKTRACE__))

      conn
      |> put_status(:internal_server_error)
      |> json(JsonRpc.error(id, :internal_error, "Internal error"))
  end

  # A browser sends Origin; other clients do not. Checking it stops a page
  # on another site from driving this server through a visitor's browser,
  # which matters most for a copy running on someone's own machine.
  defp check_origin(conn, _opts) do
    case get_req_header(conn, "origin") do
      [] ->
        conn

      [origin | _] ->
        if URI.parse(origin).host in allowed_hosts() do
          conn
        else
          conn
          |> put_status(:forbidden)
          |> json(JsonRpc.error(nil, :invalid_request, "Origin not allowed"))
          |> halt()
        end
    end
  end

  defp allowed_hosts do
    [TimbreWeb.Endpoint.config(:url)[:host], "localhost", "127.0.0.1", "::1"]
  end

  # Off unless a key is configured. This is a shared secret that keeps a
  # deployment private, not the protocol's own authorization, which is
  # OAuth and would need an authorization server.
  defp check_api_key(conn, _opts) do
    case Application.get_env(:timbre, :mcp_api_key) do
      key when is_binary(key) and key != "" ->
        if authorized?(conn, key), do: conn, else: unauthorized(conn)

      _ ->
        conn
    end
  end

  # Compared in constant time, so the response time does not reveal how
  # much of a guess was right.
  defp authorized?(conn, key) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> given | _] -> Plug.Crypto.secure_compare(given, key)
      _ -> false
    end
  end

  defp unauthorized(conn) do
    conn
    |> put_resp_header("www-authenticate", "Bearer")
    |> put_status(:unauthorized)
    |> json(JsonRpc.error(nil, :invalid_request, "A valid API key is required"))
    |> halt()
  end

  # Sent by clients on every request after the handshake. A client that
  # leaves it out predates the header and is served; one that names a
  # revision this server does not speak is told which it does.
  defp check_protocol_version(conn, _opts) do
    case get_req_header(conn, "mcp-protocol-version") do
      [] ->
        conn

      [version | _] ->
        if version in Server.versions() do
          conn
        else
          conn
          |> put_status(:bad_request)
          |> json(
            JsonRpc.error(nil, :invalid_request, "Unsupported protocol version", %{
              supported: Server.versions(),
              requested: version
            })
          )
          |> halt()
        end
    end
  end
end

defmodule Timbre.MCP.JsonRpc do
  @moduledoc """
  JSON-RPC 2.0 messages as the Model Context Protocol uses them: reading one
  decoded message and building the replies.

  MCP narrows JSON-RPC in three ways that are enforced here: a request id is
  a string or an integer and never null, `params` is an object when present,
  and one HTTP body carries one message, not a batch.
  """

  @parse_error -32_700
  @invalid_request -32_600
  @method_not_found -32_601
  @invalid_params -32_602
  @internal_error -32_603

  @type id :: String.t() | integer()

  @doc """
  Classify one decoded message.

  A request expects a reply and a notification does not. A response is
  something a client sends back to a server that asked it a question; this
  server never asks, so the caller only needs to know that it was one.
  Anything else is `{:error, reply}` with the error reply to send.
  """
  def parse(%{"jsonrpc" => "2.0", "method" => method} = message) when is_binary(method) do
    params = Map.get(message, "params", %{})

    case Map.fetch(message, "id") do
      _ when not is_map(params) ->
        {:error, error(reply_id(message), :invalid_request, "params must be an object")}

      :error ->
        {:notification, %{method: method, params: params}}

      {:ok, id} when is_binary(id) or is_integer(id) ->
        {:request, %{id: id, method: method, params: params}}

      {:ok, _} ->
        {:error, error(nil, :invalid_request, "id must be a string or an integer")}
    end
  end

  def parse(%{"jsonrpc" => "2.0", "id" => _} = message)
      when is_map_key(message, "result") or is_map_key(message, "error"),
      do: :response

  def parse(messages) when is_list(messages),
    do: {:error, error(nil, :invalid_request, "batches are not supported")}

  def parse(_), do: {:error, error(nil, :invalid_request, "not a JSON-RPC 2.0 message")}

  @doc "A successful reply to the request with this id."
  def result(id, result), do: %{jsonrpc: "2.0", id: id, result: result}

  @doc """
  An error reply. `id` is nil when the request's id could not be read.
  `code` is one of the standard names or an integer for a protocol's own.
  """
  def error(id, code, message, data \\ nil) do
    error = %{code: code(code), message: message}
    error = if data, do: Map.put(error, :data, data), else: error

    %{jsonrpc: "2.0", id: id, error: error}
  end

  defp code(:parse_error), do: @parse_error
  defp code(:invalid_request), do: @invalid_request
  defp code(:method_not_found), do: @method_not_found
  defp code(:invalid_params), do: @invalid_params
  defp code(:internal_error), do: @internal_error
  defp code(integer) when is_integer(integer), do: integer

  # An error about a request should carry its id whenever that id is usable.
  defp reply_id(%{"id" => id}) when is_binary(id) or is_integer(id), do: id
  defp reply_id(_), do: nil
end

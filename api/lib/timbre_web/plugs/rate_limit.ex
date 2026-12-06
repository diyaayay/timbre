defmodule TimbreWeb.Plugs.RateLimit do
  @moduledoc """
  Limits the endpoints that spend the model provider's quota.

  Each named bucket has two limits, set in config: one per client, so a
  single visitor cannot take every slot, and one for the whole server, so
  the day's quota cannot be spent whatever the clients look like. A request
  over either limit gets a 429 with a `retry-after` header.

      plug TimbreWeb.Plugs.RateLimit, :suggest when action == :suggest
  """
  import Plug.Conn

  alias Timbre.RateLimit

  def init(bucket) when is_atom(bucket), do: bucket

  def call(conn, bucket) do
    limits = Application.fetch_env!(:timbre, __MODULE__) |> Keyword.fetch!(bucket)
    {client_limit, client_window} = Keyword.fetch!(limits, :per_client)
    {total_limit, total_window} = Keyword.fetch!(limits, :total)

    # The client check runs first so that a client who is already over its
    # own limit does not also use up the shared one.
    with :ok <- RateLimit.hit({bucket, client_ip(conn)}, client_limit, client_window),
         :ok <- RateLimit.hit({bucket, :total}, total_limit, total_window) do
      conn
    else
      {:error, seconds} -> too_many(conn, seconds)
    end
  end

  @doc """
  The address to count against. Behind a proxy the socket's peer is the
  proxy, so the first `x-forwarded-for` entry is used when there is one. A
  client can set that header itself, so the per-client limit is a courtesy
  between honest visitors; the server-wide limit is what protects the quota.
  """
  def client_ip(conn) do
    with [value | _] <- get_req_header(conn, "x-forwarded-for"),
         [first | _] <- String.split(value, ","),
         ip when ip != "" <- String.trim(first) do
      # Bounded so a made-up header cannot store arbitrarily large keys.
      String.slice(ip, 0, 45)
    else
      _ -> conn.remote_ip |> :inet.ntoa() |> to_string()
    end
  end

  defp too_many(conn, seconds) do
    conn
    |> put_resp_header("retry-after", Integer.to_string(seconds))
    |> put_status(:too_many_requests)
    |> Phoenix.Controller.json(%{
      errors: %{detail: "too many requests, try again in #{wait(seconds)}"}
    })
    |> halt()
  end

  defp wait(seconds) when seconds < 90, do: "#{seconds} seconds"
  defp wait(seconds) when seconds < 5400, do: "#{round(seconds / 60)} minutes"
  defp wait(seconds), do: "#{round(seconds / 3600)} hours"
end

defmodule TimbreWeb.Plugs.RateLimit do
  @moduledoc """
  Limits the endpoints that spend the model provider's quota.

  Each route names a bucket; `Timbre.RateLimit.check/2` holds the limits. A
  request over one gets a 429 with a `retry-after` header.

      plug TimbreWeb.Plugs.RateLimit, :suggest when action == :suggest
  """
  import Plug.Conn

  alias Timbre.RateLimit

  def init(bucket) when is_atom(bucket), do: bucket

  def call(conn, bucket) do
    case RateLimit.check(bucket, client_ip(conn)) do
      :ok -> conn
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
      errors: %{detail: "too many requests, try again in #{RateLimit.wait(seconds)}"}
    })
    |> halt()
  end
end

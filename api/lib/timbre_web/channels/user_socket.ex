defmodule TimbreWeb.UserSocket do
  use Phoenix.Socket

  channel "session:*", TimbreWeb.SessionChannel

  # No accounts in this app: anyone with the link may join.
  @impl true
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl true
  def id(_socket), do: nil
end

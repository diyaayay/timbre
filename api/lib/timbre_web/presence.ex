defmodule TimbreWeb.Presence do
  @moduledoc "Who is in a session right now. Backed by PubSub, no database."
  use Phoenix.Presence, otp_app: :timbre, pubsub_server: Timbre.PubSub
end

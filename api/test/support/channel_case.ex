defmodule TimbreWeb.ChannelCase do
  @moduledoc """
  Test case for channels. Separate from `ConnCase` because `Plug.Conn` and
  `Phoenix.ChannelTest` both export `push/3`.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      import Phoenix.ChannelTest
      import TimbreWeb.ChannelCase

      @endpoint TimbreWeb.Endpoint
    end
  end

  setup tags do
    Timbre.DataCase.setup_sandbox(tags)
    :ok
  end
end

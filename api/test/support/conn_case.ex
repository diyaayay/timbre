defmodule TimbreWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. The database is SQLite,
  which allows one writer at a time, so tests that touch it must
  use `async: false`. Tests that never reach the database can
  use plain `ExUnit.Case, async: true` instead of this module.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint TimbreWeb.Endpoint

      use TimbreWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import TimbreWeb.ConnCase
      import Timbre.DataCase, only: [await_background_jobs: 0]
    end
  end

  setup tags do
    Timbre.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end

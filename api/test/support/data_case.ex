defmodule Timbre.DataCase do
  @moduledoc """
  Test case for modules that touch the database (contexts, schemas).

  Each test runs inside a sandboxed transaction that is rolled back when the
  test ends, so tests never see each other's rows. SQLite allows one writer at
  a time, so these tests must stay `async: false`.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias Timbre.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Timbre.DataCase
    end
  end

  setup tags do
    Timbre.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc "Check out a sandbox connection for the test process."
  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Timbre.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  @doc """
  Turn changeset errors into a map of field => [message] for assertions:

      assert %{title: ["can't be blank"]} = errors_on(changeset)
  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end

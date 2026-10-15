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
  Wait for every job under `Timbre.TaskSupervisor` to finish. A test that
  starts a background job must call this before it ends, or the job outlives
  the sandbox connection it is using.
  """
  def await_background_jobs(timeout \\ 5_000) do
    for pid <- Task.Supervisor.children(Timbre.TaskSupervisor) do
      ref = Process.monitor(pid)

      receive do
        {:DOWN, ^ref, :process, ^pid, _reason} -> :ok
      after
        timeout -> raise "background job #{inspect(pid)} did not finish in #{timeout}ms"
      end
    end

    :ok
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

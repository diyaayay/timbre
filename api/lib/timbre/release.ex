defmodule Timbre.Release do
  @moduledoc """
  Tasks run from the release binary, where Mix is not available:

      bin/timbre eval "Timbre.Release.migrate()"

  `bin/migrate` wraps that call and the deploy runs it before starting.
  """
  @app :timbre

  def migrate do
    Application.ensure_all_started(:ssl)

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp repos, do: Application.fetch_env!(@app, :ecto_repos)
end

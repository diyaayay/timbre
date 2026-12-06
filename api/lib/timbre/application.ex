defmodule Timbre.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      TimbreWeb.Telemetry,
      Timbre.Repo,
      {DNSCluster, query: Application.get_env(:timbre, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Timbre.PubSub},
      TimbreWeb.Presence,
      # Live sessions: one Server per open room, looked up by slug.
      {Registry, keys: :unique, name: Timbre.Sessions.Registry},
      {DynamicSupervisor, name: Timbre.Sessions.Supervisor, strategy: :one_for_one},
      # Background jobs that must not take a request down with them.
      {Task.Supervisor, name: Timbre.TaskSupervisor},
      # Owns the counters table; must be up before the endpoint takes requests.
      Timbre.RateLimit,
      # Start to serve requests, typically the last entry
      TimbreWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Timbre.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    TimbreWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

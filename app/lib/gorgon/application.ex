defmodule Gorgon.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        GorgonWeb.Telemetry,
        Gorgon.Repo,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:gorgon, :ecto_repos), skip: skip_migrations?()},
        {DNSCluster, query: Application.get_env(:gorgon, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Gorgon.PubSub}
      ]
      # The plan cache runs only with the web server (not for mix tasks or tests).
      |> Kernel.++(if(plan_cache?(), do: [Gorgon.Overlay.PlanCache], else: []))
      # The folder watcher likewise (it imports files as the game writes them).
      |> Kernel.++(if(watcher?(), do: [Gorgon.Overlay.Watcher], else: []))
      |> Kernel.++([GorgonWeb.Endpoint])

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Gorgon.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    GorgonWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp plan_cache? do
    Application.get_env(:gorgon, :overlay_plan_cache, true) and
      Phoenix.Endpoint.server?(:gorgon, GorgonWeb.Endpoint)
  end

  defp watcher? do
    Application.get_env(:gorgon, :overlay_watcher, true) and
      Phoenix.Endpoint.server?(:gorgon, GorgonWeb.Endpoint)
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end

defmodule OverlaySpike.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      OverlaySpikeWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:overlay_spike, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: OverlaySpike.PubSub},
      # Start a worker by calling: OverlaySpike.Worker.start_link(arg)
      # {OverlaySpike.Worker, arg},
      # Start to serve requests, typically the last entry
      OverlaySpikeWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: OverlaySpike.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    OverlaySpikeWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

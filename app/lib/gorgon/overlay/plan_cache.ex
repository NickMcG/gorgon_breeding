defmodule Gorgon.Overlay.PlanCache do
  @moduledoc """
  Runs the two-generation look-ahead (`Engine.plan(ahead: true)`, config
  `:overlay_foals` simulated foals per pair, default 400: about 90 s) in the
  background, at start and 2 s after any change (`Gorgon.Overlay`
  broadcasts), so pages show the last finished result at once. A change
  during a run queues one more run. Finished results go out as
  `{:plan, state}` on the `"gorgon:plan"` topic.
  """
  use GenServer

  require Logger

  @topic "gorgon:plan"
  @debounce 2_000

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def subscribe, do: Phoenix.PubSub.subscribe(Gorgon.PubSub, @topic)

  @doc "`%{result, computed_at, running, error}`; nil when the cache is not running."
  def get do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, :get), else: nil
  end

  @doc "Ask for a fresh run (e.g. a Refresh button)."
  def refresh, do: if(Process.whereis(__MODULE__), do: send(__MODULE__, :run))

  @impl true
  def init(_opts) do
    Gorgon.Overlay.subscribe()
    send(self(), :run)
    {:ok, %{result: nil, computed_at: nil, running: nil, again: false, timer: nil, error: nil}}
  end

  @impl true
  def handle_call(:get, _from, s),
    do:
      {:reply,
       Map.take(s, [:result, :computed_at, :error]) |> Map.put(:running, s.running != nil), s}

  @impl true
  def handle_info({:changed, _}, s) do
    if s.timer, do: Process.cancel_timer(s.timer)
    {:noreply, %{s | timer: Process.send_after(self(), :run, @debounce)}}
  end

  def handle_info(:run, %{running: nil} = s) do
    foals = Application.get_env(:gorgon, :overlay_foals, 400)
    task = Task.async(fn -> Gorgon.Engine.plan(ahead: true, foals: foals) end)
    s = %{s | running: task.ref, timer: nil}
    publish(s)
    {:noreply, s}
  end

  def handle_info(:run, s), do: {:noreply, %{s | again: true, timer: nil}}

  def handle_info({ref, result}, %{running: ref} = s) do
    Process.demonitor(ref, [:flush])

    s =
      case result do
        {:ok, r} -> %{s | result: r, computed_at: Gorgon.Overlay.now(), error: nil}
        {:error, e} -> %{s | error: inspect(e)}
      end

    finish(s)
  end

  def handle_info({:DOWN, ref, :process, _, reason}, %{running: ref} = s) do
    Logger.error("plan run failed: #{inspect(reason)}")
    finish(%{s | error: inspect(reason)})
  end

  def handle_info(_msg, s), do: {:noreply, s}

  defp finish(s) do
    s = %{s | running: nil}
    if s.again, do: send(self(), :run)
    s = %{s | again: false}
    publish(s)
    {:noreply, s}
  end

  defp publish(s) do
    Phoenix.PubSub.broadcast(
      Gorgon.PubSub,
      @topic,
      {:plan, Map.take(s, [:result, :computed_at, :error]) |> Map.put(:running, s.running != nil)}
    )
  end
end

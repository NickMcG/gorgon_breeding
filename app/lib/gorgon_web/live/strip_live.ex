defmodule GorgonWeb.StripLive do
  @moduledoc """
  The collapsed overlay: a narrow strip (about 72 pt wide) with free slots,
  the next timer, matings needing a result, the inbox count and wild horses
  to decide. Clicking it expands the window (in the Tauri shell) or opens
  Now (in a browser); the wild badge expands straight to the Wild tab.
  """
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Engine.Timers
  alias Gorgon.Overlay
  alias Gorgon.Overlay.{Inbox, Wild}

  @tick 30_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Overlay.subscribe()
      :timer.send_interval(@tick, :tick)
    end

    {:ok, socket |> assign(page_title: "Strip") |> load()}
  end

  defp load(socket) do
    status = Overlay.status()

    assign(socket,
      status: status,
      timer: Overlay.next_timer(status),
      inbox: Inbox.count(),
      wild: Wild.open_count()
    )
  end

  @impl true
  def handle_info(_msg, socket), do: {:noreply, load(socket)}

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex flex-col h-screen text-center text-xs select-none">
      <a
        href={~p"/"}
        data-shell="expand"
        title="Expand (Ctrl+Option+B)"
        class="flex-1 flex flex-col items-center gap-2 py-2 px-1 cursor-pointer hover:bg-base-200"
      >
        <div>
          <div class="text-lg font-semibold leading-none">{@status.slots}</div>
          <div class="opacity-60">{if @status.slots == 1, do: "slot", else: "slots"}</div>
          <div
            class={[
              "leading-tight",
              if(@status.open_matings >= @status.max_open_matings,
                do: "text-warning",
                else: "opacity-60"
              )
            ]}
            title="Open matings and pregnancies / game cap"
          >
            {@status.open_matings}/{@status.max_open_matings} bred
          </div>
        </div>

        <div :if={@timer.next} class="border-t border-base-content/10 pt-2 w-full">
          <div class="font-semibold">{Timers.left(@timer.next.at, @status.now)}</div>
          <div class="opacity-60 leading-tight">{@timer.next.what}</div>
          <div class="opacity-60 leading-tight">{short(@timer.next.who)}</div>
        </div>

        <div
          :if={@timer.attention > 0}
          class="badge badge-sm badge-warning"
          title="Matings needing a result"
        >
          {@timer.attention} !
        </div>

        <div :if={@inbox > 0} class="badge badge-sm badge-info" title="Inbox items">
          {@inbox} in
        </div>
      </a>

      <a
        :if={@wild > 0}
        href={~p"/wild"}
        data-shell="expand"
        data-path="/wild"
        title="Wild horses to decide"
        class="badge badge-sm badge-success mx-auto mb-2 cursor-pointer"
      >
        {@wild} wild
      </a>
    </div>
    """
  end
end

defmodule OverlaySpikeWeb.ReportsLive do
  use OverlaySpikeWeb, :live_view

  alias OverlaySpike.Reports

  # Spike: poll instead of a file watcher (watcher is Phase 6).
  @poll_ms 2_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@poll_ms, :refresh)

    socket =
      socket
      |> assign(dir: Reports.dir())
      |> stream_configure(:files, dom_id: &"file-#{Base.url_encode64(&1.name, padding: false)}")
      |> load()

    {:ok, socket}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  defp load(socket) do
    case Reports.list(socket.assigns.dir) do
      {:ok, files} ->
        socket
        |> assign(count: length(files), error: nil, newest_entity: Reports.newest_entity(files))
        |> stream(:files, files, reset: true)

      {:error, reason} ->
        socket
        |> assign(count: 0, error: :file.format_error(reason), newest_entity: nil)
        |> stream(:files, [], reset: true)
    end
  end

  defp format_time(posix) do
    posix
    |> :calendar.system_time_to_local_time(:second)
    |> NaiveDateTime.from_erl!()
    |> Calendar.strftime("%Y-%m-%d %H:%M")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section id="newest" class="space-y-1">
        <p class="text-xs uppercase opacity-60">Newest genome</p>
        <p id="newest-entity" class="text-lg font-semibold">{@newest_entity || "none"}</p>
      </section>

      <p :if={@error} id="reports-error" class="alert alert-error text-sm">
        Can't read Reports folder: {@error}
      </p>

      <section class="space-y-1">
        <p class="text-xs uppercase opacity-60">Reports ({@count})</p>
        <p class="text-xs opacity-50 break-all">{@dir}</p>
        <ul id="report-files" phx-update="stream" class="divide-y divide-base-300 text-sm">
          <li
            :for={{id, f} <- @streams.files}
            id={id}
            data-name={f.name}
            class="py-1 flex justify-between gap-2"
          >
            <span class="truncate">{f.name}</span>
            <span class="opacity-60 shrink-0">{format_time(f.mtime)}</span>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end

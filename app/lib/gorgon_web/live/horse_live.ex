defmodule GorgonWeb.HorseLive do
  @moduledoc "One horse: stats beside the model's prediction, parents and foals, images."
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Overlay

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a

  @impl true
  def mount(%{"name" => name}, _session, socket) do
    if connected?(socket), do: Overlay.subscribe()
    {:ok, socket |> assign(page_title: short(name), name: name) |> load()}
  end

  defp load(socket), do: assign(socket, h: Overlay.horse(socket.assigns.name))

  @impl true
  def handle_info({:changed, _}, socket), do: {:noreply, load(socket)}

  @impl true
  def render(assigns) do
    assigns = assign(assigns, stats: @stats)

    ~H"""
    <Layouts.app flash={@flash}>
      <p :if={@h == nil} class="text-error">No horse named {@name}.</p>

      <div :if={@h} class="space-y-3">
        <div>
          <h1 class="text-base font-semibold">{@h.horse.name}</h1>
          <p class="text-xs opacity-70">
            {@h.horse.sex || "?"} · {(@h.observation && @h.observation.breed_shown) || "breed ?"} · {@h.horse.status}
            <span :if={@h.horse.released_on}>({@h.horse.released_on})</span>
            <span :if={@h.score}>· score {num(@h.score)}</span>
          </p>
          <p class="text-xs mt-1">
            Father <.horse name={@h.horse.sire && @h.horse.sire.name} /> · Mother
            <.horse name={@h.horse.dam && @h.horse.dam.name} />
          </p>
          <p :if={@h.horse.status == "active"} class="text-xs mt-1">
            <.link navigate={"/fold?" <> URI.encode_query(%{"horse" => @h.horse.name})} class="link">
              Plan a fold-in from this horse →
            </.link>
          </p>
        </div>

        <section>
          <h2 class="section">Stats (shown · model from genome)</h2>
          <div :for={s <- @stats} class="flex justify-between">
            <span>{stat_label(s)}</span>
            <span>
              <b>{num(@h.observation && Map.get(@h.observation, s))}</b>
              <span class="opacity-60">· {num(@h.prediction && @h.prediction[s])}</span>
            </span>
          </div>
          <p :if={@h.observation == nil} class="text-xs opacity-60">No stats recorded.</p>
        </section>

        <section :if={@h.progress}>
          <h2 class="section">Toward the target</h2>
          <p>
            wanted positions shown {@h.progress.met} / {@h.progress.total} · fixed {@h.progress.fixed}
            <span :if={@h.progress.unknown > 0} class="opacity-60">· {@h.progress.unknown} unknown</span>
          </p>
        </section>

        <section :if={@h.observation}>
          <h2 class="section">Looks</h2>
          <p :for={{label, v} <- looks(@h.observation)} :if={v not in [nil, ""]} class="text-xs">
            <span class="opacity-60">{label}:</span> {v}
          </p>
        </section>

        <section :if={@h.foals != []}>
          <h2 class="section">Foals</h2>
          <p class="flex flex-wrap gap-x-2">
            <.horse :for={f <- @h.foals} name={f.name} />
          </p>
        </section>

        <section :if={@h.images != []}>
          <h2 class="section">Saved images</h2>
          <img
            :for={img <- Enum.take(@h.images, 4)}
            src={~p"/horse-images/#{String.split(img, "/")}"}
            class="rounded mb-2 w-full"
          />
        </section>
      </div>
    </Layouts.app>
    """
  end

  defp looks(o) do
    [
      {"Height", o.height_relation && "#{o.height_relation} #{o.height_reference}"},
      {"Coat", o.coat},
      {"Markings", o.markings},
      {"Mane", o.mane},
      {"Effects", o.effects},
      {"Notes", o.notes}
    ]
  end
end

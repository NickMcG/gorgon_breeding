defmodule GorgonWeb.StableLive do
  @moduledoc "Each horse's worth to the program (Engine.stable), with Release."
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Engine
  alias Gorgon.Genetics.{GeneTable, Layout}
  alias Gorgon.Overlay

  @profile Gorgon.Species.Horse

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Overlay.subscribe()
    {:ok, socket |> assign(page_title: "Stable") |> load()}
  end

  defp load(socket) do
    case Engine.stable() do
      {:ok, r} -> assign(socket, stable: r, error: nil)
      {:error, e} -> assign(socket, stable: nil, error: inspect(e))
    end
  end

  @impl true
  def handle_info({:changed, _}, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("release", %{"name" => name}, socket) do
    socket =
      case Overlay.release(name) do
        {:ok, _} -> put_flash(socket, :info, "#{name} marked released in horse_stats.csv")
        {:error, e} -> put_flash(socket, :error, "Not recorded: #{inspect(e)}")
      end

    {:noreply, load(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:stable}>
      <p :if={@error} class="text-error">Cannot evaluate: {@error}</p>

      <div :if={@stable} class="space-y-3">
        <div class="flex justify-between text-xs opacity-60">
          <span>{length(@stable.rows)} horses · {@stable.slots} free slots</span>
          <span>round value {num(@stable.round_value)} ({@stable.mares} best mares)</span>
        </div>

        <section :for={
          {verdict, title} <- [
            keep: "Keep",
            check_alleles: "Check alleles",
            candidate: "Release candidates"
          ]
        }>
          <h2 class="section">{title}</h2>
          <div :for={h <- rows(@stable.rows, verdict)} class="card-row">
            <div class="flex justify-between">
              <span>
                <.horse name={h.name} />
                <span class="opacity-60 text-xs">{sex(h.sex)} · {h.breed || "?"}</span>
              </span>
              <span :if={h.score}>score {num(h.score)}</span>
            </div>
            <div class="text-xs opacity-80 mt-0.5">
              best {num(elem(h.best, 0))} × {short(elem(h.best, 1))} · loss <b>{num(h.loss)}</b>
              <span :if={h.sex_unique != []}>· last of sex for {length(h.sex_unique)}</span>
            </div>
            <div :if={h.unique != []} class="text-xs text-warning mt-0.5">
              only carrier: {alleles(h.unique, @stable.target)}
            </div>
            <div :if={h.headgear != []} class="text-xs mt-0.5">
              headgear candidates: {headgear(h.headgear)}
            </div>
            <div :if={verdict != :keep} class="flex justify-end mt-1">
              <button
                class="btn btn-xs btn-outline btn-error"
                phx-click="release"
                phx-value-name={h.name}
                data-confirm={confirm_text(h, @stable)}
              >
                Release…
              </button>
            </div>
          </div>
          <p :if={rows(@stable.rows, verdict) == []} class="opacity-60 text-xs">None.</p>
        </section>

        <p class="text-xs opacity-50">
          loss = how much next round's value drops without the horse; it looks one round ahead, so a backup stallion can show 0. Headgear candidates are unverified hypotheses; * = only carrier.
        </p>
      </div>
    </Layouts.app>
    """
  end

  defp rows(rows, verdict),
    do:
      rows
      |> Enum.filter(&(&1.verdict == verdict))
      |> Enum.sort_by(&{-&1.loss, -elem(&1.best, 0)})

  defp sex("male"), do: "M"
  defp sex("female"), do: "F"
  defp sex(_), do: "?"

  defp alleles(list, target) do
    effects = GeneTable.effects(@profile)
    layout = @profile.layout()

    Enum.map_join(list, ", ", fn {i, want} ->
      stat =
        case Gorgon.Engine.Target.effect_of(effects, i, want) do
          {stat, _} -> stat_label(stat)
          nil -> if i in target.switch.positions, do: "#{target.breed} switch", else: "no stat"
        end

      "#{Layout.coord_of_index(layout, i)} #{if want == :recessive, do: "R", else: "D"} (#{stat})"
    end)
  end

  defp headgear(hg) do
    layout = @profile.layout()

    Enum.map_join(hg, " ", fn {i, sole} ->
      Layout.coord_of_index(layout, i) <> if(sole, do: "*", else: "")
    end)
  end

  defp confirm_text(h, stable) do
    rec = stable.stats_status[h.name] || %{}

    [
      "Release #{h.name}? This marks it released in horse_stats.csv; release it in game yourself.",
      h.unique != [] &&
        "It is the only carrier of #{length(h.unique)} wanted allele(s): #{alleles(h.unique, stable.target)}.",
      Enum.any?(h.headgear, &elem(&1, 1)) && "It is the only carrier of a headgear candidate.",
      !(rec[:height] && rec[:coat]) && "Height or visuals are not recorded yet."
    ]
    |> Enum.filter(& &1)
    |> Enum.join("\n\n")
  end
end

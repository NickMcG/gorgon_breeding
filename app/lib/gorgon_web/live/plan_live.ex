defmodule GorgonWeb.PlanLive do
  @moduledoc "The look-ahead plan: this round's suggested matings, and every sire for a chosen mare."
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Overlay
  alias Gorgon.Overlay.PlanCache

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: PlanCache.subscribe()
    {:ok, assign(socket, page_title: "Plan", plan: PlanCache.get(), open_mare: nil)}
  end

  @impl true
  def handle_info({:plan, plan}, socket), do: {:noreply, assign(socket, plan: plan)}

  @impl true
  def handle_event("start", %{"sire" => sire, "dam" => dam}, socket) do
    socket =
      case Overlay.start_mating(sire, dam) do
        {:ok, _, _} -> put_flash(socket, :info, "Mating started: #{short(sire)} × #{short(dam)}")
        {:error, e} -> put_flash(socket, :error, "Not recorded: #{inspect(e)}")
      end

    {:noreply, socket}
  end

  def handle_event("mare", %{"dam" => dam}, socket),
    do:
      {:noreply,
       assign(socket, open_mare: if(socket.assigns.open_mare == dam, do: nil, else: dam))}

  def handle_event("refresh", _, socket) do
    PlanCache.refresh()
    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:plan}>
      <p :if={@plan == nil} class="opacity-60">Plan not running (start with mix phx.server).</p>
      <p :if={@plan && @plan.result == nil && !@plan.error} class="opacity-60">
        Computing the plan (about 90 s)…
      </p>
      <p :if={@plan && @plan.error} class="text-error">Plan failed: {@plan.error}</p>

      <div :if={@plan && @plan.result} class="space-y-4">
        <div class="flex justify-between items-baseline text-xs opacity-60">
          <span>
            {@plan.result.foals} foals per pair · {clock(@plan.computed_at)}<span :if={@plan.running}> · recomputing…</span>
          </span>
          <button class="btn btn-xs btn-ghost" phx-click="refresh">Refresh</button>
        </div>

        <section>
          <h2 class="section">
            Suggested this round ({@plan.result.starts} can start: {@plan.result.slots} free slots, {@plan.result.open_matings}/{@plan.result.max_open_matings} open matings)
          </h2>
          <p :if={@plan.result.round == []} class="opacity-60">
            None: no free slot or no available mare.
          </p>
          <div :for={p <- @plan.result.round} class="card-row">
            <div class="flex justify-between">
              <span><.horse name={p.sire} /> × <.horse name={p.dam} /></span>
              <span>gain <b>{num(p.gain)}</b> <span class="opacity-60">±{num(2 * p.gain_se)}</span></span>
            </div>
            <div class="flex justify-between items-center mt-1 text-xs">
              <span class="opacity-70">
                next foal {num(p.value)} · P(Sb) {pct(p.p_breed)} · success {chance(
                  p.mating && p.mating.success
                )} · male {chance(p.mating && p.mating.male)}
              </span>
              <button
                class="btn btn-xs btn-primary"
                phx-click="start"
                phx-value-sire={p.sire}
                phx-value-dam={p.dam}
              >Start</button>
            </div>
          </div>
          <p class="text-xs opacity-50">
            gain = how much the foal raises next round's value (a filly as a new mare, a colt as a better stallion). Sires within the ± noise are ties, won by the better next foal.
          </p>
        </section>

        <section>
          <h2 class="section">Each mare's best mating next round</h2>
          <div :for={
            {{mare, {v, sire}}, i} <-
              @plan.result.mare_best |> Enum.sort_by(fn {_, {v, _}} -> -v end) |> Enum.with_index(1)
          }>
            <button
              class="w-full flex justify-between py-0.5 hover:bg-base-200 rounded"
              phx-click="mare"
              phx-value-dam={mare}
            >
              <span>
                <span class={[i > @plan.result.mares_per_round && "opacity-50"]}>{short(mare)}</span>
                <span class="opacity-60">× {short(sire)}</span>
              </span>
              <span>{num(v)}</span>
            </button>
            <div :if={@open_mare == mare} class="ml-3 mb-2 text-xs">
              <p :if={sires(@plan.result.pairs, mare) == []} class="opacity-60">
                Not available this round (pregnant or mating).
              </p>
              <div
                :for={p <- sires(@plan.result.pairs, mare)}
                class="flex justify-between items-center py-0.5"
              >
                <span><.horse name={p.sire} />
                gain {num(p.gain)} ±{num(2 * p.gain_se)} · foal {num(p.value)} · P(Sb) {pct(p.p_breed)}</span>
                <button
                  class="btn btn-xs"
                  phx-click="start"
                  phx-value-sire={p.sire}
                  phx-value-dam={p.dam}
                >Start</button>
              </div>
            </div>
          </div>
          <p class="text-xs opacity-50">
            Round value {num(@plan.result.round_value)}: the {@plan.result.mares_per_round} best mares (one per free slot). Tap a mare for every sire.
          </p>
        </section>
      </div>
    </Layouts.app>
    """
  end

  defp sires(pairs, mare),
    do: pairs |> Enum.filter(&(&1.dam == mare)) |> Enum.sort_by(&(-&1.gain))
end

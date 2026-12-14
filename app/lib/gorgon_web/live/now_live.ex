defmodule GorgonWeb.NowLive do
  @moduledoc "Home: matings in progress, who is busy, slots, and the next suggested mating."
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Engine.Timers
  alias Gorgon.Overlay
  alias Gorgon.Overlay.{Inbox, PlanCache}

  @tick 30_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Overlay.subscribe()
      PlanCache.subscribe()
      :timer.send_interval(@tick, :tick)
    end

    {:ok,
     socket
     |> assign(
       page_title: "Now",
       plan: PlanCache.get(),
       born: nil,
       refit: nil,
       chances: %{"sire" => "", "dam" => "", "success" => "", "male" => "", "note" => ""},
       release: nil,
       expected: nil
     )
     |> load()
     |> check_model()
     |> check_release()}
  end

  # Release suggestion when matings wait for a slot (about 0.2 s).
  defp check_release(socket) do
    plan = socket.assigns.plan && socket.assigns.plan.result
    status = socket.assigns.status

    if connected?(socket) and plan,
      do: start_async(socket, :release, fn -> Overlay.release_suggestion(plan, status) end),
      else: socket
  end

  # Whether a refit on the current data differs from the active fit (about
  # 0.7 s, so in the background; only after data changes).
  defp check_model(socket) do
    if connected?(socket),
      do: start_async(socket, :refit, fn -> Gorgon.Overlay.Models.review() end),
      else: socket
  end

  @impl true
  def handle_async(:refit, {:ok, r}, socket),
    do: {:noreply, assign(socket, refit: if(Gorgon.Overlay.Models.refit_ready?(r), do: r.stats))}

  def handle_async(:refit, _, socket), do: {:noreply, socket}

  def handle_async(:release, {:ok, r}, socket), do: {:noreply, assign(socket, release: r)}
  def handle_async(:release, _, socket), do: {:noreply, socket}

  defp load(socket) do
    horses = Gorgon.Registry.list_horses(status: "active")
    names = fn sex -> for(h <- horses, h.sex == sex, do: h.name) |> Enum.sort() end

    assign(socket,
      status: Overlay.status(),
      inbox: Inbox.count(),
      males: names.("male"),
      females: names.("female")
    )
  end

  @impl true
  def handle_info(:tick, socket), do: {:noreply, load(socket)}

  def handle_info({:changed, _}, socket),
    do: {:noreply, socket |> load() |> check_model() |> check_release()}

  def handle_info({:plan, plan}, socket),
    do: {:noreply, socket |> assign(plan: plan) |> check_release()}

  @impl true
  def handle_event("chances_change", %{"c" => c}, socket) do
    {:noreply,
     assign(socket, chances: c, expected: Overlay.expected_chances(c["sire"], c["dam"]))}
  end

  def handle_event("chances_save", %{"c" => c}, socket) do
    case Overlay.record_chances(c["sire"], c["dam"], c["success"], c["male"], c["note"]) do
      {:ok, r} ->
        {:noreply,
         socket
         |> put_flash(if(r.misses == [], do: :info, else: :error), chances_message(c, r))
         |> assign(chances: Map.merge(c, %{"success" => "", "male" => "", "note" => ""}))
         |> load()}

      {:error, msg} ->
        {:noreply, put_flash(socket, :error, "Not recorded: #{msg}")}
    end
  end

  def handle_event("release", %{"name" => name}, socket) do
    socket =
      case Overlay.release(name) do
        {:ok, _} ->
          put_flash(
            socket,
            :info,
            "#{name} marked released in horse_stats.csv; release it in game"
          )

        {:error, e} ->
          put_flash(socket, :error, "Not recorded: #{inspect(e)}")
      end

    {:noreply, socket |> load() |> check_release()}
  end

  def handle_event("start", %{"sire" => sire, "dam" => dam}, socket) do
    {:noreply,
     socket
     |> result(Overlay.start_mating(sire, dam), "Mating started: #{short(sire)} × #{short(dam)}")
     |> load()}
  end

  def handle_event("result", %{"sire" => sire, "dam" => dam, "result" => r}, socket) do
    {:noreply,
     socket
     |> result(Overlay.mating_result(sire, dam, r), "#{short(sire)} × #{short(dam)}: #{r}")
     |> load()}
  end

  def handle_event("born_form", %{"sire" => sire, "dam" => dam}, socket),
    do: {:noreply, assign(socket, born: {sire, dam})}

  def handle_event("born", %{"sire" => sire, "dam" => dam, "foal" => foal}, socket) do
    {:noreply,
     socket
     |> assign(born: nil)
     |> result(
       Overlay.mating_result(sire, dam, "foal", String.trim(foal)),
       "Foal recorded for #{short(sire)} × #{short(dam)}"
     )
     |> load()}
  end

  def handle_event("cancel_born", _, socket), do: {:noreply, assign(socket, born: nil)}

  defp result(socket, {:ok, _, _}, msg), do: put_flash(socket, :info, msg)

  defp result(socket, {:error, e}, _),
    do: put_flash(socket, :error, "Not recorded: #{inspect(e)}")

  # Horses of a suggested pair that can't mate yet: mating or recovering.
  defp busy_horses(p, status),
    do: for(name <- [p.sire, p.dam], b = Overlay.busy(name, status), do: {name, b})

  defp busy_text(%{doing: {:mating, partner}, until: until, ready: ready}, now) do
    "busy: mating with #{short(partner)}" <>
      if(until, do: " for #{Timers.left(until, now)}", else: "") <>
      if(ready,
        do: "; can mate again at #{clock(ready)} (in #{Timers.left(ready, now)})",
        else: ""
      )
  end

  defp busy_text(%{doing: :recovering, ready: ready}, now),
    do: "recovering: can mate again at #{clock(ready)} (in #{Timers.left(ready, now)})"

  # Starting a pair with a busy horse asks first (the game would refuse).
  defp busy_confirm(p, status) do
    case busy_horses(p, status) do
      [] ->
        nil

      list ->
        Enum.map_join(list, " ", fn {n, b} -> "#{short(n)} is #{busy_word(b)}." end) <>
          " Start #{short(p.sire)} × #{short(p.dam)} anyway?"
    end
  end

  defp busy_word(%{doing: {:mating, partner}}), do: "still mating with #{short(partner)}"
  defp busy_word(%{doing: :recovering}), do: "still recovering"

  # The plan's suggested round, minus pairs already started.
  defp suggestions(nil, _status), do: []
  defp suggestions(%{result: nil}, _status), do: []

  defp suggestions(%{result: r}, status) do
    busy = MapSet.new(status.open, & &1.dam)
    r.round |> Enum.reject(&MapSet.member?(busy, &1.dam)) |> Enum.take(status.starts)
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, suggested: suggestions(assigns.plan, assigns.status))

    ~H"""
    <Layouts.app flash={@flash} active={:now}>
      <div class="flex justify-between items-baseline">
        <span class="font-semibold">
          {plural(@status.slots, "free slot")} ·
          <span class={@status.open_matings >= @status.max_open_matings && "text-warning"}>
            {@status.open_matings}/{@status.max_open_matings} open matings
          </span>
        </span>
        <span class="opacity-60">{@status.horses} horses, {@status.busy} mares busy · {clock(
          @status.now
        )}</span>
      </div>

      <.link :if={@refit} navigate={~p"/model"} class="card-row block mt-2 hover:bg-base-200">
        <span class="badge badge-sm badge-info">model</span>
        A refit on {@refit.proposed.horses} horses is ready to review (out-of-sample error {@refit.proposed.loo_error})
      </.link>

      <.link :if={@inbox > 0} navigate={~p"/inbox"} class="card-row block mt-2 hover:bg-base-200">
        <span class="badge badge-sm badge-warning">{@inbox}</span>
        {if @inbox == 1, do: "item", else: "items"} in the inbox to review
      </.link>

      <section>
        <h2 class="section">In progress</h2>
        <p :if={@status.open == []} class="opacity-60">Nothing in progress.</p>
        <div :for={m <- @status.open} class="card-row">
          <div class="flex justify-between">
            <span><.horse name={m.sire} /> × <.horse name={m.dam} /></span>
            <span class={["badge badge-sm", stage_class(m.stage)]}>{stage_text(m)}</span>
          </div>
          <div class="flex justify-between items-center mt-1">
            <span class="opacity-60 text-xs">{stage_detail(m, @status.now)}</span>
            <div :if={m.result == "pending"} class="flex gap-1">
              <button
                class="btn btn-xs btn-success"
                phx-click="result"
                phx-value-sire={m.sire}
                phx-value-dam={m.dam}
                phx-value-result="pregnant"
              >Pregnant</button>
              <button
                class="btn btn-xs btn-error"
                phx-click="result"
                phx-value-sire={m.sire}
                phx-value-dam={m.dam}
                phx-value-result="none"
              >Failed</button>
            </div>
            <div :if={m.result == "pregnant"} class="flex gap-1">
              <button
                class="btn btn-xs"
                phx-click="born_form"
                phx-value-sire={m.sire}
                phx-value-dam={m.dam}
              >Born</button>
            </div>
          </div>
          <form :if={@born == {m.sire, m.dam}} id="born" phx-submit="born" class="flex gap-1 mt-2">
            <input type="hidden" name="sire" value={m.sire} />
            <input type="hidden" name="dam" value={m.dam} />
            <input
              name="foal"
              placeholder="Foal name, e.g. Baby Horse 229 (optional)"
              class="input input-xs flex-1"
            />
            <button class="btn btn-xs btn-primary">Save</button>
            <button type="button" class="btn btn-xs" phx-click="cancel_born">Cancel</button>
          </form>
        </div>
      </section>

      <section :if={@status.ready != %{}}>
        <h2 class="section">Busy or recovering</h2>
        <div
          :for={{name, at} <- Enum.sort_by(@status.ready, fn {_, at} -> at end, NaiveDateTime)}
          class="flex justify-between"
        >
          <.horse name={name} />
          <span>ready in {Timers.left(at, @status.now)} <span class="opacity-60">({clock(at)})</span></span>
        </div>
      </section>

      <section>
        <h2 class="section">Next suggested</h2>
        <p :if={@plan == nil} class="opacity-60">Plan not running (start with mix phx.server).</p>
        <p :if={@plan && @plan.result == nil} class="opacity-60">Computing the plan (about 90 s)…</p>
        <p :if={@plan && @plan.result && @suggested == []} class="opacity-60">
          {cond do
            @status.open_matings >= @status.max_open_matings ->
              "No suggestion: at the game's cap of #{@status.max_open_matings} open matings and pregnancies."

            @status.slots <= 0 ->
              "No suggestion: no free slot."

            true ->
              "No suggestion: no free mare."
          end}
        </p>
        <div :for={p <- Enum.take(@suggested, 3)} class="card-row">
          <div class="flex justify-between">
            <span><.horse name={p.sire} /> × <.horse name={p.dam} /></span>
            <span>gain {num(p.gain)} · next foal {num(p.value)}</span>
          </div>
          <div
            :for={{name, b} <- busy_horses(p, @status)}
            class="text-xs text-warning font-semibold mt-1"
          >
            ⚠ {short(name)} {busy_text(b, @status.now)}
          </div>
          <div class="flex justify-between items-center mt-1">
            <span class="opacity-60 text-xs">
              success {chance(p.mating && p.mating.success)} · male {chance(p.mating && p.mating.male)}
            </span>
            <button
              class="btn btn-xs btn-primary"
              phx-click="start"
              phx-value-sire={p.sire}
              phx-value-dam={p.dam}
              data-confirm={busy_confirm(p, @status)}
            >Start mating</button>
          </div>
        </div>
        <div :if={@release} class="card-row mt-2">
          <div class="font-semibold">
            Stable full: {plural(length(@release.waiting), "mating")} {if length(@release.waiting) ==
                                                                            1,
                                                                          do: "waits",
                                                                          else: "wait"} for a slot
          </div>
          <div class="text-xs opacity-80">
            {Enum.map_join(@release.waiting, ", ", &"#{short(&1.sire)} × #{short(&1.dam)}")} ·
            release {@release.needed} to make room:
          </div>
          <div :for={p <- @release.picks} class="flex justify-between items-center mt-1">
            <span>
              <.horse name={p.name} />
              <span class="text-xs opacity-70">
                next round value -{num(p.loss)}
                <span :if={not visuals_done?(@release.visuals[p.name])} class="text-warning">
                  · record height and looks first
                </span>
              </span>
            </span>
            <button
              class="btn btn-xs btn-outline btn-error"
              phx-click="release"
              phx-value-name={p.name}
              data-confirm={release_confirm(p, @release.visuals[p.name])}
            >
              Release…
            </button>
          </div>
          <div :if={@release.no_genome != []} class="text-xs text-warning mt-1">
            Not ranked (no genes exported): {Enum.map_join(@release.no_genome, ", ", &short/1)}. Export their genes to include them.
          </div>
          <div :if={@release.short > 0} class="text-xs text-warning mt-1">
            {@release.short} more would cost the last carrier of a wanted allele or headgear candidate; see the Stable tab.
          </div>
        </div>

        <p :if={@plan && @plan.computed_at} class="opacity-50 text-xs mt-1">
          Plan from {clock(@plan.computed_at)}<span :if={@plan.running}> · recomputing…</span>
        </p>
      </section>

      <details class="card-row" open={@chances["sire"] != ""}>
        <summary class="cursor-pointer section">Chances shown in game</summary>
        <form
          id="chances"
          phx-change="chances_change"
          phx-submit="chances_save"
          class="space-y-1 mt-1"
        >
          <div class="flex gap-1">
            <select name="c[sire]" class="select select-xs flex-1">
              <option value="">sire</option>
              <option :for={n <- @males} value={n} selected={@chances["sire"] == n}>
                {short(n)}
              </option>
            </select>
            <select name="c[dam]" class="select select-xs flex-1">
              <option value="">dam</option>
              <option :for={n <- @females} value={n} selected={@chances["dam"] == n}>
                {short(n)}
              </option>
            </select>
          </div>
          <div class="flex gap-1 items-center">
            <input
              name="c[success]"
              value={@chances["success"]}
              placeholder="success %"
              inputmode="decimal"
              class="input input-xs w-24"
            />
            <input
              name="c[male]"
              value={@chances["male"]}
              placeholder="male %"
              inputmode="decimal"
              class="input input-xs w-24"
            />
            <button class="btn btn-xs btn-primary ml-auto">Save</button>
          </div>
          <input
            name="c[note]"
            value={@chances["note"]}
            placeholder="note (optional)"
            class="input input-xs w-full"
          />
          <div :if={@expected} class="text-xs opacity-70">
            Formula today: success {chance(@expected.success)} · male {chance(@expected.male)}
          </div>
        </form>
      </details>
    </Layouts.app>
    """
  end

  defp chances_message(c, r) do
    pair = "#{short(c["sire"])} × #{short(c["dam"])}"
    where = if r.on_open_mating, do: "on the open mating", else: "as a check"

    case r.misses do
      [] ->
        "#{pair}: recorded #{where}; matches the formula"

      misses ->
        "#{pair}: recorded #{where}, but differs from the formula: " <>
          Enum.map_join(misses, ", ", fn {name, shown, want} ->
            "#{name} #{chance(shown)} (formula #{chance(want)})"
          end) <> ". Typo, or did something change (bonus, moon phase)?"
    end
  end

  defp visuals_done?(v), do: v != nil and v.height not in [nil, ""] and v.coat not in [nil, ""]

  defp release_confirm(p, v) do
    [
      "Release #{p.name}? This marks it released in horse_stats.csv; release it in game yourself.",
      not visuals_done?(v) && "Its height or looks are not recorded yet.",
      "Next round's value drops by #{num(p.loss)}."
    ]
    |> Enum.filter(& &1)
    |> Enum.join("\n\n")
  end

  defp plural(1, word), do: "1 #{word}"
  defp plural(n, word), do: "#{n} #{word}s"

  defp stage_text(%{stage: :mating}), do: "mating"
  defp stage_text(%{stage: :awaiting_result}), do: "result?"
  defp stage_text(%{stage: :pregnant}), do: "pregnant"
  defp stage_text(%{stage: :due}), do: "due"

  defp stage_class(:awaiting_result), do: "badge-warning"
  defp stage_class(:due), do: "badge-warning"
  defp stage_class(:pregnant), do: "badge-success"
  defp stage_class(_), do: "badge-info"

  defp stage_detail(%{until: nil, mated_on: d}, _now), do: "since #{d} (no start time recorded)"

  defp stage_detail(%{stage: :mating, until: u}, now),
    do: "ends in #{Timers.left(u, now)} (#{clock(u)})"

  defp stage_detail(%{stage: :awaiting_result, until: u}, _now),
    do: "ended #{clock(u)}: record the result"

  defp stage_detail(%{stage: :pregnant, until: u}, now),
    do: "due in #{Timers.left(u, now)} (#{clock(u)})"

  defp stage_detail(%{stage: :due, until: u}, _now), do: "due since #{clock(u)}"
end

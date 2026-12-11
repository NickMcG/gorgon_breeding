defmodule GorgonWeb.FoldLive do
  @moduledoc """
  Fold-in plan (`Gorgon.Engine.fold/2`) for a donor: `/fold?horse=NAME` (an
  active horse, judged against the others) or `/fold?wild=ID` (a wild
  candidate; `&sex=` when its sex is not set on the card). Shows the plan
  with today's stable and, when one sex has no clarified horse, with a
  hypothetical one, to show what it would save. Alleles can be ticked off
  to fold in fewer at a time.
  """
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Engine
  alias Gorgon.Overlay.Wild

  @impl true
  def mount(_params, _session, socket),
    do:
      {:ok,
       assign(socket, page_title: "Fold-in", plan: nil, error: nil, chosen: nil, running: false)}

  @impl true
  def handle_params(params, _uri, socket) do
    donor = donor(params)

    socket =
      assign(socket,
        donor: donor,
        params: params,
        chosen: nil,
        plan: nil,
        error: if(match?({:error, _}, donor), do: describe(elem(donor, 1)))
      )

    {:noreply, run(socket)}
  end

  defp donor(%{"horse" => name}), do: {:horse, name}

  defp donor(%{"wild" => id} = p) do
    case Wild.get(id) do
      nil -> {:error, {:no_candidate, id}}
      e -> {:genome, e.name, e.states, e.sex || p["sex"], id}
    end
  end

  defp donor(_), do: {:error, :no_donor}

  defp run(%{assigns: %{donor: {:error, _}}} = socket), do: socket

  defp run(socket) do
    donor =
      case socket.assigns.donor do
        {:genome, name, states, sex, _id} -> {:genome, name, states, sex}
        d -> d
      end

    chosen = socket.assigns.chosen

    socket
    |> assign(error: nil, running: true)
    |> start_async(:fold, fn -> Engine.fold(donor, alleles: chosen) end)
  end

  @impl true
  def handle_async(:fold, {:ok, {:ok, plan}}, socket),
    do: {:noreply, assign(socket, plan: plan, chosen: plan.alleles, running: false)}

  def handle_async(:fold, {:ok, {:error, e}}, socket),
    do: {:noreply, assign(socket, error: describe(e), running: false)}

  def handle_async(:fold, {:exit, reason}, socket),
    do: {:noreply, assign(socket, error: "Failed: #{inspect(reason)}", running: false)}

  @impl true
  def handle_event("alleles", params, socket) do
    plan = socket.assigns.plan
    ticked = Map.get(params, "a", [])
    chosen = for {i, w} <- plan.unique, "#{i}" in ticked, do: {i, w}

    if chosen == [],
      do: {:noreply, assign(socket, chosen: [], error: describe(:no_alleles))},
      else: {:noreply, socket |> assign(chosen: chosen) |> run()}
  end

  defp describe(:no_sex), do: "Set its sex first (on the Wild card, or pick one below)."
  defp describe(:no_alleles), do: "No alleles to fold in: tick at least one."

  defp describe(:nothing_unique),
    do: "It carries no wanted allele that the rest of the stable lacks: nothing to fold in."

  defp describe(:no_scores), do: "No horse of the target breed has recorded stats."

  defp describe(:no_clarified_anchor),
    do: "No clarified horse to breed carriers back to."

  defp describe({:no_partner, sex}), do: "No #{sex} in the stable to breed it with."
  defp describe({:not_found, name}), do: "#{name} is not an active horse with genes."
  defp describe({:no_candidate, id}), do: "No wild candidate #{id}."
  defp describe(:no_donor), do: "Open a fold-in from a Wild card or a horse's page."
  defp describe(e), do: inspect(e)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-3">
        <div>
          <h1 class="text-base font-semibold">Fold-in: {donor_name(@donor)}</h1>
          <p class="text-xs opacity-70">
            Bring its alleles into the clarified line by breeding carriers back to it.
            Simulated (200 trials, active model).
          </p>
        </div>

        <div :if={sex_missing?(@donor)} class="text-sm">
          Sex not set on the card. Plan it as:
          <.link patch={sex_path(@params, "female")} class="link">female</.link>
          · <.link patch={sex_path(@params, "male")} class="link">male</.link>
        </div>

        <p :if={@error} class="text-error text-sm">{@error}</p>
        <p :if={@running} class="opacity-60">Simulating…</p>

        <div :if={@plan} class="space-y-3">
          <section>
            <h2 class="section">Alleles to fold in</h2>
            <form id="alleles" phx-change="alleles" class="text-sm">
              <input type="hidden" name="a[]" value="" />
              <label :for={{i, w} <- @plan.unique} class="flex items-center gap-2">
                <input
                  type="checkbox"
                  name="a[]"
                  value={i}
                  checked={{i, w} in @chosen}
                  class="checkbox checkbox-xs"
                />
                {alleles([{i, w}], @plan.target)}
              </label>
            </form>
            <p class="text-xs opacity-60 mt-1">
              Each one halves the chance a foal carries them all; fold fewer at a time if a step needs many foals.
            </p>
          </section>

          <.scenario :if={@error == nil} s={@plan.today} title="With today's stable" />

          <.scenario
            :if={@error == nil and @plan.clarified}
            s={@plan.clarified}
            title={"With a #{short_hyp(@plan.clarified.hypothetical)} (hypothetical)"}
          />

          <p :if={@error == nil and @plan.clarified} class="text-sm">
            {saving(@plan.today, @plan.clarified)}
          </p>

          <section class="text-xs opacity-70 space-y-1">
            <p>
              Slots: the donor until the first carrier is kept, then one carrier at a time.
              Foals that don't qualify can be released.
            </p>
            <p>
              Done = a {@plan.target.breed} carrier with a predicted score of at least {num(
                @plan.today.bar
              )} (95% of the best recorded). Days assume one foal at a time:
              3 days of gestation plus 6 h per mating attempt, divided by the success chance.
            </p>
          </section>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :s, :map, required: true
  attr :title, :string, required: true

  defp scenario(assigns) do
    ~H"""
    <section>
      <h2 class="section">{@title}</h2>
      <p class="text-sm">
        Keep {keep_text(@s)}. First mating: {pair_text(@s.donor_sex, @s.donor, @s.first_partner)}.
      </p>
      <p class="text-sm">
        <b>Done within {length(@s.gens)} generations: {pct(@s.p_done)}</b>
        <span :if={@s.days}>
          · median {days(@s.days.p50)} (10-90%: {days(@s.days.p10)}–{days(@s.days.p90)}), {num(
            @s.gens_done.p50
          )} generations
        </span>
      </p>
      <table class="table table-xs mt-1">
        <thead>
          <tr>
            <th>Gen</th>
            <th>Foals</th>
            <th>Days</th>
            <th>Score</th>
            <th title="kept foals that are the target breed">Breed</th>
            <th>Done</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={g <- @s.gens}>
            <td>{g.gen}</td>
            <td>{one(g.foals)}</td>
            <td>{num(g.days)}</td>
            <td>{num(g.score)}</td>
            <td>{pct(g.p_breed)}</td>
            <td>{pct(g.done_by)}</td>
          </tr>
        </tbody>
      </table>
      <p class="text-xs opacity-60">
        Foals = foals bred per generation until one qualifies (average); Score = the kept carrier's predicted score.
        Generations reached by fewer trials are averaged over those.
      </p>
      <p :if={@s.intercross} class="text-sm mt-1">
        Then, for the recessive allele(s): a carrier of the other sex from the last pair
        (~{one(@s.intercross.sibling_foals)} foals), then carrier × carrier until a foal shows them
        (~{one(@s.intercross.foals)} foals): {days(@s.intercross.days)} more,
        foal score {num(@s.intercross.score)}, succeeds in {pct(@s.intercross.p_ok)} of trials.
        A recessive only shows in a horse with two copies, so the line keeps it only while
        both parents carry it.
      </p>
    </section>
    """
  end

  defp keep_text(%{keep: keep, anchors: a}) do
    Enum.map_join(keep, " and ", fn
      "female" -> "fillies carrying the alleles (back to #{name(a["male"].name)})"
      "male" -> "colts carrying the alleles (back to #{name(a["female"].name)})"
    end)
  end

  defp pair_text("male", donor, partner), do: "#{name(donor)} × #{name(partner)}"
  defp pair_text("female", donor, partner), do: "#{name(partner)} × #{name(donor)}"

  # Short names; the hypothetical horse as "a 197-level mare".
  defp name("(" <> _ = hyp), do: "a " <> short_hyp(hyp)
  defp name(n), do: short(n)

  defp saving(today, clar) do
    cond do
      today.days && clar.days ->
        d = today.days.p50 - clar.days.p50

        "A #{short_hyp(clar.hypothetical)} would save about #{days(d)} (median), " <>
          "because carriers of both sexes could go back to a clarified partner."

      clar.days ->
        "Only with a #{short_hyp(clar.hypothetical)} does it finish within the generations simulated."

      true ->
        ""
    end
  end

  defp short_hyp(name),
    do: name |> String.trim_leading("(") |> String.trim_trailing(")") |> short_in()

  defp short_in("Baby Horse " <> rest), do: rest
  defp short_in(s), do: s

  defp days(nil), do: "-"
  defp days(d), do: "#{round(d)} days"

  defp one(nil), do: "-"
  defp one(x), do: :erlang.float_to_binary(x / 1, decimals: 1)

  defp donor_name({:horse, name}), do: name
  defp donor_name({:genome, name, _, _, _}), do: name
  defp donor_name(_), do: "?"

  defp sex_missing?({:genome, _, _, sex, _}), do: sex not in ["male", "female"]
  defp sex_missing?(_), do: false

  defp sex_path(params, sex), do: "/fold?" <> URI.encode_query(Map.put(params, "sex", sex))
end

defmodule Gorgon.Engine.Lookahead do
  @moduledoc """
  Two-generation look-ahead (species-generic).

  Foals can breed at birth and stallions are busy only a few hours, so time
  is counted in rounds of one pregnancy (~3 days): each mare carries one
  foal per round, and a stallion can cover several mares. So a round's
  output is the sum, over the mares bred, of each mare's best mating; with
  `k` mares bred per round (limited by free stable slots), the round value
  is the sum of the `k` best mares' best matings.

  For each pair, `foals` foal genomes are drawn from the exact per-position
  distribution, each with a sex from the game's male chance:

    * a filly joins the mares: her best mating with a stable stallion counts
      if it beats the weakest of the `k` best mares
    * a colt may improve any mare's best mating (pregnant mares included:
      they are free again by then)

  Next-round values use the fast estimate (`Gorgon.Engine.Expect`).

    * `gain`: expected increase of the round value; the ranking key
    * `gain_se`: its standard error (simulation noise)
    * `p_gain`: chance the foal increases it at all
    * `partners`: whom the useful foals mate with best, and how often
    * the first foal's own numbers come from `Plan.rank/6` (simulated)

  Siblings of the same round are not paired with each other, and a foal's
  own score (as a horse to keep) is not counted: only what it adds to
  breeding.
  """

  alias Gorgon.Engine.{Expect, Plan}
  alias Gorgon.Genetics.Offspring

  @default_foals 100

  @doc """
  `sires`, `dams`: pairs to evaluate now (`%{name, states, virility}`).
  `males`, `females`: every stable horse of each sex (partners next round).
  Options: `:foals`, `:seed`, `:priors`, `:breed_orders`, `:mares_per_round`
  (default 4), plus `Plan.rank` options (`:samples`, `:best`).
  """
  def run(profile, params, target, sires, dams, males, females, opts \\ []) do
    ctx = Expect.context(profile, params, target, opts[:breed_orders], opts[:priors])
    n = opts[:foals] || @default_foals
    seed = opts[:seed] || 1
    k = max(opts[:mares_per_round] || 4, 1)

    # Each mare's best mating now: {value, sire}.
    mare_best =
      Map.new(females, fn d ->
        {d.name,
         males
         |> Enum.map(&{Expect.pair(ctx, &1.states, d.states).value, &1.name})
         |> Enum.max(fn -> {0.0, nil} end)}
      end)

    base_round = round_value(Map.values(mare_best) |> Enum.map(&elem(&1, 0)), k)
    ranked = Plan.rank(profile, params, target, sires, dams, opts)

    pairs =
      ranked
      |> Enum.map(fn p ->
        sire = Enum.find(sires, &(&1.name == p.sire))
        dam = Enum.find(dams, &(&1.name == p.dam))
        dist = Offspring.distribution(sire.states, dam.states, opts[:priors])
        p_male = if p.mating, do: p.mating.male / 100, else: 0.5
        rng = :rand.seed_s(:exsss, {seed, :erlang.phash2({p.sire, p.dam}), 7})

        {results, _rng} =
          Enum.map_reduce(1..n, rng, fn _, rng ->
            {states, rng} = draw_genome(dist, rng)
            {u, rng} = :rand.uniform_s(rng)
            sex = if u < p_male, do: "male", else: "female"

            {gain, partner} =
              foal_gain(ctx, sex, states, males, females, mare_best, base_round, k)

            {%{sex: sex, gain: gain, partner: partner}, rng}
          end)

        gains = Enum.map(results, & &1.gain)
        mean = Enum.sum(gains) / n
        var = Enum.sum(Enum.map(gains, &((&1 - mean) * (&1 - mean)))) / max(n - 1, 1)

        Map.merge(p, %{
          gain: mean,
          gain_se: :math.sqrt(var / n),
          p_gain: Enum.count(results, &(&1.gain > 0)) / n,
          gain_by_sex:
            Map.new(["male", "female"], fn sex ->
              {sex,
               results
               |> Enum.filter(&(&1.sex == sex))
               |> Enum.map(& &1.gain)
               |> Enum.sum()
               |> Kernel./(n)}
            end),
          partners:
            results
            |> Enum.filter(&(&1.gain > 0))
            |> Enum.frequencies_by(& &1.partner)
            |> Enum.sort_by(fn {_, c} -> -c end)
        })
      end)
      |> Enum.sort_by(&{-&1.gain, -&1.value})

    %{
      round_value: base_round,
      mares_per_round: k,
      mare_best: mare_best,
      pairs: pairs,
      foals: n
    }
  end

  # Sum of the k best mare values.
  defp round_value(values, k), do: values |> Enum.sort(:desc) |> Enum.take(k) |> Enum.sum()

  # A filly: her best mating joins the mares. A colt: each mare keeps the
  # better of her current best and him. Returns {gain, partner}: the partner
  # is the filly's best stallion, or the mare the colt helps most.
  defp foal_gain(ctx, "female", states, males, _females, mare_best, base, k) do
    {v, sire} =
      males
      |> Enum.map(&{Expect.pair(ctx, &1.states, states).value, &1.name})
      |> Enum.max(fn -> {0.0, nil} end)

    values = [v | Enum.map(Map.values(mare_best), &elem(&1, 0))]
    {round_value(values, k) - base, sire}
  end

  defp foal_gain(ctx, "male", states, _males, females, mare_best, base, k) do
    improved =
      for d <- females do
        {old, _} = mare_best[d.name]
        new = Expect.pair(ctx, states, d.states).value
        {max(old, new), new - old, d.name}
      end

    gain = round_value(Enum.map(improved, &elem(&1, 0)), k) - base
    {_, _, mare} = Enum.max_by(improved, &elem(&1, 1), fn -> {0, 0, nil} end)
    {gain, mare}
  end

  # A foal genome drawn from the per-position distribution.
  defp draw_genome(dist, rng) do
    {chars, rng} =
      Enum.map_reduce(Tuple.to_list(dist), rng, fn {d, x, _r}, rng ->
        {u, rng} = :rand.uniform_s(rng)
        {if(u <= d, do: ?D, else: if(u <= d + x, do: ?x, else: ?R)), rng}
      end)

    {:erlang.list_to_binary(chars), rng}
  end

  @doc """
  One mating per available mare, best mares first, at most `slots` matings
  (each foal needs a stable slot). For each mare, sires whose gain is within
  two standard errors of her best are ties (simulation noise); among them
  the one with the better next foal wins.
  """
  def round(pairs, slots) do
    pairs
    |> Enum.group_by(& &1.dam)
    |> Enum.map(fn {_dam, ps} ->
      top = Enum.max_by(ps, & &1.gain)
      ties = Enum.filter(ps, &(&1.gain >= top.gain - 2 * top.gain_se))
      Enum.max_by(ties, &{&1.value, &1.gain})
    end)
    |> Enum.sort_by(&{-&1.gain, -&1.value})
    |> Enum.take(max(slots, 0))
  end
end

defmodule Gorgon.Engine.Predict do
  @moduledoc """
  Predicts a foal of `sire` x `dam` (states strings).

    * per-position distribution and expected mixed positions: exact
    * the first ruled breed's chance (Standardbred): exact Poisson-binomial
    * breed split and stats: seeded Monte Carlo, so results repeat. Each
      simulated foal gets a breed from its own switch draws, then stats from
      that breed's active chromosomes, which keeps the two coupled. Stat
      draws add normal noise with the model fit's typical error, so the
      10-90% ranges cover model error, not only inheritance.

  Every result carries a breed guess: the most likely breed, with basis
  `:rule` (verified threshold) or `:guess`.

  With `opts[:breed_orders]` (an active breed fit), each simulated foal is
  classified under every feasible priority order: `p_rule` is the share of
  foals whose breed is certain under all of them. A foal whose breed the
  orders disagree on gets the breed of one order drawn at random, with
  mid-range thresholds (orders are treated as equally likely). A breed's basis is `:rule`
  only when all of its foals are certain. `exact` is then only the chance of
  reaching the Standardbred threshold, an upper bound on being Standardbred.

  With `keep_samples: true` the result also has `foals`, every simulated
  foal as `{breed, stats}`, and `dist`, the exact per-position distribution.
  """

  alias Gorgon.Engine.{BreedRule, StatModel}
  alias Gorgon.Learning.BreedOrder
  alias Gorgon.Genetics.{GeneTable, Layout, Offspring}

  @default_samples 10_000

  def pair(profile, params, sire, dam, opts \\ []) do
    samples = opts[:samples] || @default_samples
    seed = opts[:seed] || 1
    dist = Offspring.distribution(sire, dam, opts[:priors])
    ctx = context(profile, params, dist, opts[:breed_orders])

    {_rng, tally, values} =
      Enum.reduce(1..samples, {:rand.seed_s(:exsss, {seed, 17, 29}), %{}, %{}}, fn _,
                                                                                   {rng, tally,
                                                                                    values} ->
        {breed, basis, stats, rng} = simulate(ctx, rng)
        rule = if basis == :rule, do: 1, else: 0

        {rng, Map.update(tally, breed, {1, rule}, fn {n, r} -> {n + 1, r + rule} end),
         Map.update(values, breed, [stats], &[stats | &1])}
      end)

    breeds =
      tally
      |> Enum.map(fn {name, {n, rule}} ->
        %{
          name: name,
          p: n / samples,
          p_rule: rule / samples,
          basis: basis(ctx, name, n, rule)
        }
      end)
      |> Enum.sort_by(&(-&1.p))

    all_stats = values |> Map.values() |> List.flatten()

    result = %{
      samples: samples,
      seed: seed,
      expected_mixed: Offspring.expected_mixed(dist),
      exact: exact(ctx),
      breeds: breeds,
      guess: hd(breeds),
      stats: summarize(profile, all_stats),
      stats_by_breed: Map.new(values, fn {b, list} -> {b, summarize(profile, list)} end)
    }

    # Every simulated foal as {breed, stats}, and the exact distribution, for
    # callers that score them (not stored: tuples don't encode as JSON).
    if opts[:keep_samples],
      do:
        Map.merge(result, %{
          foals: for({b, list} <- values, st <- list, do: {b, st}),
          dist: dist
        }),
      else: result
  end

  defp context(profile, params, dist, orders) do
    layout = profile.layout()
    breeds = profile.breeds()

    %{
      profile: profile,
      params: params,
      orders: orders,
      effects: GeneTable.effects(profile),
      dist: dist,
      thresholds:
        dist |> Tuple.to_list() |> Enum.map(fn {d, x, _} -> {d, d + x} end) |> List.to_tuple(),
      breeds: breeds,
      ruled: Enum.map(BreedRule.ruled_breeds(profile), & &1.name),
      switches: Enum.map(breeds, &{&1, Layout.range(layout, &1.switch_chromosome)}),
      rest:
        Map.new(breeds, fn b ->
          {b.name, Enum.flat_map(tl(b.chromosomes), &Layout.range(layout, &1))}
        end),
      universal: Enum.flat_map(profile.universal_chromosomes(), &Layout.range(layout, &1))
    }
  end

  defp simulate(ctx, rng) do
    {switch_draws, rng} =
      Enum.map_reduce(ctx.switches, rng, fn {breed, positions}, rng ->
        {draws, rng} = draw_all(ctx, positions, rng)
        {{breed.name, draws}, rng}
      end)

    counts =
      Map.new(switch_draws, fn {name, draws} ->
        {name, Enum.count(draws, fn {_, c} -> BreedRule.expressed?(ctx.profile, c) end)}
      end)

    {breed, basis} = BreedRule.classify_counts(ctx.profile, counts, ctx.orders)
    {breed, rng} = uncertain_breed(ctx, breed, basis, counts, rng)
    {rest, rng} = draw_all(ctx, ctx.universal ++ ctx.rest[breed], rng)
    {_, switch} = List.keyfind(switch_draws, breed, 0)
    active = rest ++ switch

    stat_counts =
      Enum.reduce(active, Map.new(ctx.profile.stats(), &{&1, {0, 0}}), fn {i, c}, acc ->
        StatModel.add(acc, StatModel.effect(ctx.profile, ctx.effects, i, c))
      end)

    # Each simulated value also carries the model's typical error, so the
    # ranges cover model misfit as well as inheritance.
    {stats, rng} =
      Enum.map_reduce(stat_counts, rng, fn {s, c}, rng ->
        {z, rng} = :rand.normal_s(rng)
        {{s, StatModel.value(ctx.params, breed, s, c, z * ctx.params.error)}, rng}
      end)

    {breed, basis, Map.new(stats), rng}
  end

  # When the feasible orders disagree, the foal's breed comes from one order
  # drawn at random (orders treated as equally likely), with mid-range
  # thresholds. (Before 2026-12-07: the majority over orders, which turned a
  # 60/40 split into a certainty.)
  defp uncertain_breed(%{orders: orders}, breed, :guess, counts, rng)
       when is_list(orders) and orders != [] do
    {u, rng} = :rand.uniform_s(length(orders), rng)
    {BreedOrder.mid_breed(Enum.at(orders, u - 1), counts) || breed, rng}
  end

  defp uncertain_breed(_ctx, breed, _basis, _counts, rng), do: {breed, rng}

  defp draw_all(ctx, positions, rng) do
    Enum.map_reduce(positions, rng, fn i, rng ->
      {u, rng} = :rand.uniform_s(rng)
      {pd, pdx} = elem(ctx.thresholds, i)
      c = if u <= pd, do: ?D, else: if(u <= pdx, do: ?x, else: ?R)
      {{i, c}, rng}
    end)
  end

  defp exact(%{ruled: []}), do: %{}

  defp exact(ctx) do
    [first | _] = BreedRule.ruled_breeds(ctx.profile)
    {_, positions} = Enum.find(ctx.switches, fn {b, _} -> b.name == first.name end)

    probs =
      Enum.map(positions, fn i ->
        {d, x, _} = elem(ctx.dist, i)
        if ctx.profile.mixed_expresses_dominant?(), do: d + x, else: d
      end)

    %{first.name => BreedRule.p_at_least(probs, first.threshold)}
  end

  # Without a breed fit, a breed's basis is fixed by the profile's rule.
  defp basis(%{orders: orders} = ctx, name, _n, _rule) when orders in [nil, []],
    do: if(name in ctx.ruled, do: :rule, else: :guess)

  defp basis(_ctx, _name, n, rule), do: if(rule == n, do: :rule, else: :guess)

  defp summarize(profile, stats_list) do
    n = length(stats_list)

    Map.new(profile.stats(), fn stat ->
      known = for s <- stats_list, v = s[stat], v != nil, do: v
      {stat, summary(known, n)}
    end)
  end

  defp summary([], n),
    do: %{mean: nil, p10: nil, p50: nil, p90: nil, unknown: (n > 0 && 1.0) || nil}

  defp summary(values, n) do
    sorted = Enum.sort(values)
    k = length(sorted)
    pick = fn q -> Enum.at(sorted, min(k - 1, trunc(q * k))) end

    %{
      mean: Enum.sum(sorted) / k,
      p10: pick.(0.1),
      p50: pick.(0.5),
      p90: pick.(0.9),
      unknown: (n - k) / n
    }
  end
end

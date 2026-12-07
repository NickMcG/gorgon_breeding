defmodule Gorgon.Engine.Expect do
  @moduledoc """
  Fast, simulation-free estimate of a pair's next-foal value (used by the
  two-generation look-ahead, where simulating every grandfoal is too slow).

  Positions are independent (verified inheritance), so for each stat under
  the target breed the sum of gene effects has an exact mean and variance;
  the stat is treated as normal with that mean and variance plus the model's
  own error, and its expected value after clamping to [floor, cap] is
  computed in closed form. The score is the weighted sum of those expected
  values (`Target.score/1` weights).

  The chance of the target breed, per feasible breed order: every breed
  checked before it stays below the middle of its threshold range and the
  target reaches the middle of its own (the mid-range rule `Predict` uses to
  guess a breed), exact per breed (Poisson-binomial) since switches are
  independent. The chance is the average over orders. (`Predict` takes a
  majority vote over orders per foal instead, so the two can differ when
  orders disagree.) Switch positions have no stat effects, so breed and
  stats are independent.

  Value = P(target breed) x expected score; other breeds count 0, as in
  `Plan`. It is an approximation: compare with `Plan.rank/6` (simulated).
  """

  alias Gorgon.Engine.{StatModel, Target}
  alias Gorgon.Genetics.{GeneTable, Layout, Offspring}

  @doc """
  Precomputes what a pair evaluation needs. `orders`: feasible breed orders
  (nil for the profile's rule only). `priors`: pass-D chances for `?`.
  """
  def context(profile, params, target, orders, priors) do
    effects = GeneTable.effects(profile)
    layout = profile.layout()
    breed = target.breed

    positions =
      for i <- StatModel.active_positions(profile, breed),
          {dom, rec} = elem(effects, i),
          dom != nil or rec != nil,
          do: {i, contributions(params, dom, rec)}

    {lo, _hi} = target.switch.threshold || {12, 12}

    %{
      profile: profile,
      params: params,
      breed: breed,
      mixed_dom: profile.mixed_expresses_dominant?(),
      positions: positions,
      switch: target.switch.positions,
      threshold: lo,
      orders: order_limits(profile, layout, breed, orders, lo),
      priors: priors || List.to_tuple(List.duplicate(0.5, layout.total))
    }
  end

  # Per position: [{stat, value if expressed, value if not}].
  defp contributions(params, dom, rec) do
    w = fn {stat, sign} ->
      {wp, wn} = Map.get(params.by_stat, stat, {params.positive, params.negative})
      {stat, if(sign > 0, do: wp, else: -wn)}
    end

    d = dom && w.(dom)
    r = rec && w.(rec)

    [d, r]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&elem(&1, 0))
    |> Enum.uniq()
    |> Enum.map(fn stat ->
      a = if d && elem(d, 0) == stat, do: elem(d, 1), else: 0.0
      b = if r && elem(r, 0) == stat, do: elem(r, 1), else: 0.0
      {stat, a, b}
    end)
  end

  # Per feasible order: the target's own mid-range threshold, and each
  # breed checked before it with its switch positions and mid-range
  # threshold (as whole counts: it fires at >= k). Without orders, the
  # profile's threshold alone.
  defp order_limits(_profile, _layout, _breed, orders, lo) when orders in [nil, []],
    do: %{orders: [{lo, []}], switches: %{}}

  defp order_limits(profile, layout, breed, orders, _lo) do
    limits =
      Enum.map(orders, fn order ->
        {before, [{^breed, tlo, thi} | _]} =
          Enum.split_while(order, fn {b, _, _} -> b != breed end)

        {ceil((tlo + thi) / 2), for({b, blo, bhi} <- before, do: {b, ceil((blo + bhi) / 2)})}
      end)

    switches =
      for {_, before} <- limits,
          {b, _} <- before,
          into: %{},
          do:
            {b,
             Layout.range(
               layout,
               Enum.find(profile.breeds(), &(&1.name == b)).switch_chromosome
             )}

    %{orders: limits, switches: switches}
  end

  @doc """
  `%{value, p_breed, score, stats}` for a foal of two genomes (states).
  """
  def pair(ctx, sire, dam) do
    pe = fn i ->
      prior = elem(ctx.priors, i)
      {d, x, _r} = Offspring.cross(pass(sire, i, prior), pass(dam, i, prior))
      if ctx.mixed_dom, do: d + x, else: d
    end

    # Each breed's switch count distribution once, then every order reads
    # its thresholds from it.
    own = count_dist(Enum.map(ctx.switch, pe))
    rivals = Map.new(ctx.orders.switches, fn {b, ps} -> {b, count_dist(Enum.map(ps, pe))} end)

    p_breed =
      ctx.orders.orders
      |> Enum.map(fn {k, before} ->
        at_least(own, k) *
          Enum.reduce(before, 1.0, fn {b, kb}, acc -> acc * (1 - at_least(rivals[b], kb)) end)
      end)
      |> then(&(Enum.sum(&1) / length(&1)))

    sums =
      Enum.reduce(ctx.positions, %{}, fn {i, contribs}, acc ->
        p = pe.(i)

        Enum.reduce(contribs, acc, fn {stat, a, b}, acc ->
          {m, v} = Map.get(acc, stat, {0.0, 0.0})
          Map.put(acc, stat, {m + p * a + (1 - p) * b, v + p * (1 - p) * (a - b) * (a - b)})
        end)
      end)

    stats =
      for stat <- ctx.profile.stats(),
          base = get_in(ctx.params.bases, [ctx.breed, stat]),
          base != nil,
          into: %{} do
        {m, v} = Map.get(sums, stat, {0.0, 0.0})
        cap = get_in(ctx.params.caps, [ctx.breed, stat]) || ctx.params.ceiling
        sd = :math.sqrt(v + ctx.params.error * ctx.params.error)
        {stat, clamped_mean(base + m, sd, ctx.params.floor, min(cap, 100))}
      end

    score = Target.score(stats)
    %{value: p_breed * score, p_breed: p_breed, score: score, stats: stats}
  end

  defp pass(states, i, prior), do: Offspring.pass_d(:binary.at(states, i), prior)

  # Distribution of the number of expressed positions (Poisson-binomial), as
  # a tuple indexed by count; and the chance of at least k.
  defp count_dist(probs) do
    probs
    |> Enum.reduce([1.0], fn p, dist ->
      Enum.zip_with([0.0 | dist], dist ++ [0.0], fn shifted, same ->
        shifted * p + same * (1 - p)
      end)
    end)
    |> List.to_tuple()
  end

  defp at_least(dist, k) when k <= 0, do: Enum.sum(Tuple.to_list(dist))
  defp at_least(dist, k) when k >= tuple_size(dist), do: 0.0

  defp at_least(dist, k),
    do: Enum.reduce(k..(tuple_size(dist) - 1)//1, 0.0, &(&2 + elem(dist, &1)))

  @doc "E[clamp(X, lo, hi)] for X normal with mean `mu` and sd `sd`."
  def clamped_mean(mu, sd, lo, hi) when sd <= 0, do: mu |> max(lo) |> min(hi)

  def clamped_mean(mu, sd, lo, hi) do
    a = (lo - mu) / sd
    b = (hi - mu) / sd

    lo * cdf(a) + hi * (1 - cdf(b)) + mu * (cdf(b) - cdf(a)) + sd * (pdf(a) - pdf(b))
  end

  defp cdf(z), do: 0.5 * (1 + :math.erf(z / :math.sqrt(2)))
  defp pdf(z), do: :math.exp(-z * z / 2) / :math.sqrt(2 * :math.pi())
end

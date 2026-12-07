defmodule Gorgon.Engine.Target do
  @moduledoc """
  Target-genome solver (species-generic): the genome that maximises the
  score for one breed under the active stat model.

  Score (Nick, 2026-12-07, a first attempt): the sum of every stat capped at
  100, with Intelligence weighted 0.1 (low priority, high or low both fine).

  For each position on the breed's active chromosomes (universal plus its
  four), the solver compares the scored value of the dominant effect (shown
  by D, or x when mixed expresses dominant) with the recessive effect (R) and
  wants the better one: `:expressed` (D or x; D breeds true) or `:recessive`
  (R). Positions with no stat effect are free. Breed constraints:

    * the breed's own switch: every position `:expressed` (at least
      `threshold` must be in the foal; all D breeds true)
    * every breed that may be checked before it (any feasible order of the
      active breed fit): its switch `:recessive`, and below its smallest
      possible threshold

  Per stat, the ceiling is the base plus the weight times the positions that
  can add to it. If the ceiling passes the cap, the extra positions are
  surplus: any of them may be given up (for headgear or height later).

  `assume: [{index, state}]` fixes positions (what-if, e.g. a horn
  hypothesis) and reports what they cost.
  """

  alias Gorgon.Engine.StatModel
  alias Gorgon.Genetics.{GeneTable, Layout}

  @score_weights %{intelligence: 0.1}

  @doc "Weight of a stat in the score."
  def score_weight(stat), do: Map.get(@score_weights, stat, 1.0)

  @doc "Score of a stat map (`nil` counts as 0); every stat capped at 100."
  def score(stats) do
    Enum.reduce(stats, 0.0, fn
      {_s, nil}, acc -> acc
      {s, v}, acc -> acc + score_weight(s) * min(v, 100)
    end)
  end

  @doc """
  Solves for `breed`. Options: `:orders` (feasible breed orders from the
  active breed fit), `:assume` (`[{index, :expressed | :recessive}]`).
  """
  def solve(profile, params, breed, opts \\ []) do
    effects = GeneTable.effects(profile)
    layout = profile.layout()
    b = Enum.find(profile.breeds(), &(&1.name == breed)) || raise ArgumentError, breed
    switch = MapSet.new(Layout.range(layout, b.switch_chromosome))
    assume = Map.new(opts[:assume] || [])

    stat_positions =
      for i <- StatModel.active_positions(profile, breed),
          not MapSet.member?(switch, i),
          want = best_state(params, effects, i),
          want != nil,
          into: %{},
          do: {i, want}

    switch_positions = Map.new(switch, &{&1, :expressed})
    rivals = rivals(profile, breed, opts[:orders])

    rival_positions =
      for {name, _max} <- rivals,
          rb = Enum.find(profile.breeds(), &(&1.name == name)),
          i <- Layout.range(layout, rb.switch_chromosome),
          into: %{},
          do: {i, :recessive}

    free_want = Map.merge(rival_positions, Map.merge(stat_positions, switch_positions))
    want = Map.merge(free_want, assume)

    %{
      breed: breed,
      want: want,
      stat_positions: Map.keys(stat_positions) |> Enum.sort(),
      switch: %{
        positions: Enum.sort(MapSet.to_list(switch)),
        threshold: own_threshold(profile, breed, opts[:orders])
      },
      rivals: rivals,
      stats: ceilings(profile, params, effects, breed, want),
      unconstrained: ceilings(profile, params, effects, breed, free_want),
      assumed: assume
    }
  end

  # The state whose effect scores higher, or nil if equal (no stat effect).
  defp best_state(params, effects, i) do
    {dom, rec} = elem(effects, i)
    d = gain(params, dom)
    r = gain(params, rec)

    cond do
      d > r -> :expressed
      r > d -> :recessive
      true -> nil
    end
  end

  defp gain(_params, nil), do: 0.0

  defp gain(params, {stat, sign}) do
    {w, _} = Map.get(params.by_stat, stat, {params.positive, params.negative})
    sign * w * score_weight(stat)
  end

  @doc "The effect a position applies when in the wanted state."
  def effect_of(effects, i, :expressed), do: elem(elem(effects, i), 0)
  def effect_of(effects, i, :recessive), do: elem(elem(effects, i), 1)

  # Per stat: base, weight, positions adding / taking away in the wanted
  # genome, its value (capped), the plus positions needed to reach the cap,
  # and the surplus.
  defp ceilings(profile, params, effects, breed, want) do
    active = MapSet.new(StatModel.active_positions(profile, breed))

    counts =
      Enum.reduce(want, Map.new(profile.stats(), &{&1, {0, 0}}), fn {i, state}, acc ->
        if MapSet.member?(active, i),
          do: StatModel.add(acc, effect_of(effects, i, state)),
          else: acc
      end)

    Map.new(counts, fn {stat, {n_pos, n_neg} = c} ->
      base = get_in(params.bases, [breed, stat])
      {w, w_neg} = Map.get(params.by_stat, stat, {params.positive, params.negative})
      cap = get_in(params.caps, [breed, stat]) || params.ceiling

      {stat,
       if base do
         raw = base + w * n_pos - w_neg * n_neg
         needed = max(0, ceil((cap - base + w_neg * n_neg) / w))

         %{
           base: base,
           weight: w,
           plus: n_pos,
           minus: n_neg,
           raw: raw,
           value: StatModel.value(params, breed, stat, c),
           cap: cap,
           needed: needed,
           surplus: n_pos - needed
         }
       end}
    end)
  end

  # Breeds that may be checked before `breed` in some feasible order, with the
  # most switch positions they may show (below their smallest threshold).
  defp rivals(_profile, _breed, orders) when orders in [nil, []], do: []

  defp rivals(_profile, breed, orders) do
    orders
    |> Enum.flat_map(fn order ->
      order
      |> Enum.take_while(fn {b, _, _} -> b != breed end)
      |> Enum.map(fn {b, lo, _hi} -> {b, lo - 1} end)
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {b, maxes} -> {b, Enum.min(maxes)} end)
    |> Enum.sort()
  end

  defp own_threshold(profile, breed, orders) when orders in [nil, []] do
    b = Enum.find(profile.breeds(), &(&1.name == breed))
    b.threshold && {b.threshold, b.threshold}
  end

  defp own_threshold(_profile, breed, orders) do
    ranges = for o <- orders, {^breed, lo, hi} <- o, do: {lo, hi}

    if ranges == [],
      do: nil,
      else: {Enum.min(Enum.map(ranges, &elem(&1, 0))), Enum.max(Enum.map(ranges, &elem(&1, 1)))}
  end

  @doc """
  Whether `state` meets a wanted state: `:yes`, `:no` or `:unknown`.
  """
  def meets(_want, ??, _mixed_dom), do: :unknown
  def meets(:expressed, ?D, _), do: :yes
  def meets(:expressed, ?x, mixed_dom), do: if(mixed_dom, do: :yes, else: :no)
  def meets(:expressed, ?R, _), do: :no
  def meets(:recessive, ?R, _), do: :yes
  def meets(:recessive, ?x, mixed_dom), do: if(mixed_dom, do: :no, else: :yes)
  def meets(:recessive, ?D, _), do: :no

  @doc "Whether a state carries at least one allele of the wanted kind."
  def carries?(:expressed, c), do: c in [?D, ?x]
  def carries?(:recessive, c), do: c in [?R, ?x]

  @doc "Whether a state is fixed (homozygous) in the wanted kind."
  def fixed?(:expressed, c), do: c == ?D
  def fixed?(:recessive, c), do: c == ?R

  @doc """
  How close a genome is: wanted positions met (shown now), fixed (breeds
  true), and unknown. Counts the stat positions and the breed's switch.
  """
  def progress(profile, target, states) do
    mixed = profile.mixed_expresses_dominant?()
    positions = target.stat_positions ++ target.switch.positions

    Enum.reduce(positions, %{total: length(positions), met: 0, fixed: 0, unknown: 0}, fn i, acc ->
      want = target.want[i]
      c = :binary.at(states, i)

      acc
      |> bump(:met, meets(want, c, mixed) == :yes)
      |> bump(:fixed, c != ?? and fixed?(want, c))
      |> bump(:unknown, c == ??)
    end)
  end

  defp bump(acc, key, true), do: Map.update!(acc, key, &(&1 + 1))
  defp bump(acc, _key, false), do: acc

  @doc """
  Wanted alleles no genome in `genomes` (`[{name, states}]`) carries, and the
  stat ceilings reachable with only the alleles that some horse carries.
  """
  def availability(profile, params, target, genomes) do
    effects = GeneTable.effects(profile)

    missing =
      for i <- target.stat_positions ++ target.switch.positions,
          want = target.want[i],
          not Enum.any?(genomes, fn {_, s} -> carries?(want, :binary.at(s, i)) end),
          do: i

    missing_set = MapSet.new(missing)

    # Without a carrier the position stays in the other state.
    reachable_want =
      Map.new(target.want, fn {i, want} ->
        if MapSet.member?(missing_set, i), do: {i, flip(want)}, else: {i, want}
      end)

    %{
      missing: missing,
      reachable: ceilings(profile, params, effects, target.breed, reachable_want)
    }
  end

  defp flip(:expressed), do: :recessive
  defp flip(:recessive), do: :expressed
end

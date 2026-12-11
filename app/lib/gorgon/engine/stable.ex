defmodule Gorgon.Engine.Stable do
  @moduledoc """
  Stable management (species-generic): what each horse is worth to the
  breeding program, and which horses to release when slots run short.

  A horse's worth has two parts, reported separately so the trade-off stays
  visible:

    * `loss`: how much the round value drops without it. The round value is
      the look-ahead's (`Gorgon.Engine.Lookahead`): the sum of the `k` best
      mares' best matings, each mating valued by the fast estimate
      (`Gorgon.Engine.Expect`). A mare outside the `k` best, or a stallion
      who is nobody's best partner, has loss 0.
    * `unique`: wanted alleles (target stat positions and the breed switch)
      that no other active horse carries. Losing one is permanent unless an
      outside horse brings it back, so these are flagged, never decided
      automatically. `sex_unique`: wanted alleles this horse is the last of
      its sex to carry (others of the other sex still do).

  Wild and bred horses are judged the same way. Unknown states (`?`) never
  count as carrying.
  """

  alias Gorgon.Engine.{Expect, Target}

  @doc """
  `horses`: `[%{name, sex, states, score}]` (score may be nil).
  Options: `:mares` (k, default 4), `:headgear` (`[{index, want}]` candidate
  positions to report carriers of).

  Returns `%{round_value, mares, rows}`; each row adds `best` (`{value,
  partner}`), `loss`, `unique`, `sex_unique`, `headgear` (`[{index,
  sole?}]`) and `verdict`: `:keep` (loss > 0), `:check_alleles` (loss 0,
  but the only carrier of a wanted allele or a headgear candidate) or
  `:candidate`.
  """
  def evaluate(ctx, target, horses, opts \\ []) do
    k = max(opts[:mares] || 4, 1)
    values = pair_values(ctx, horses)
    names = Enum.map(horses, & &1.name)
    rv = round_value(values, horses, names, k)
    carriers = carriers(target, horses)
    headgear = opts[:headgear] || []

    rows =
      for h <- horses do
        loss = rv - round_value(values, horses, List.delete(names, h.name), k)
        unique = unique_alleles(carriers, h, names)
        sex_unique = sex_unique_alleles(carriers, h, horses, names) -- unique

        sole = sole_headgear(headgear, h, horses, names)

        hg =
          for {i, want} <- headgear,
              Target.carries?(want, :binary.at(h.states, i)),
              do: {i, i in sole}

        Map.merge(h, %{
          best: best(values, horses, h),
          loss: clean(loss),
          unique: unique,
          sex_unique: sex_unique,
          headgear: hg,
          verdict: verdict(clean(loss), unique ++ for({i, true} <- hg, do: i))
        })
      end

    %{round_value: rv, mares: k, rows: rows}
  end

  defp verdict(loss, _unique) when loss > 0, do: :keep
  defp verdict(_loss, [_ | _]), do: :check_alleles
  defp verdict(_, []), do: :candidate

  # Floating-point noise from summing in a different order.
  defp clean(x) when abs(x) < 1.0e-6, do: 0.0
  defp clean(x), do: x

  @doc """
  Chooses `n` horses to release, one at a time: each step releases the horse
  whose loss (given those already chosen) is smallest, then the weaker best
  mating, then the lower score. Horses that are the last carrier of a wanted
  allele or of a headgear candidate (`:headgear`) are skipped unless
  `allow_allele_loss: true`. Horses named in `:protect` (e.g. in an open
  mating, or in a mating about to start) are never chosen.

  Returns `%{picks: [%{name, loss, unique, headgear}], round_value_after,
  short}` (`headgear`: sole-carried candidate positions);
  `short` is how many could not be chosen without losing an allele. This is
  greedy: good, not guaranteed best.
  """
  def release(ctx, target, horses, n, opts \\ []) do
    k = max(opts[:mares] || 4, 1)
    allow = opts[:allow_allele_loss] || false
    protect = opts[:protect] || []
    values = pair_values(ctx, horses)
    carriers = carriers(target, horses)

    {picks, names} =
      Enum.reduce_while(1..max(n, 1)//1, {[], Enum.map(horses, & &1.name)}, fn _,
                                                                               {picks, names} ->
        if length(picks) >= n do
          {:halt, {picks, names}}
        else
          rv = round_value(values, horses, names, k)

          choice =
            horses
            |> Enum.filter(&(&1.name in names and &1.name not in protect))
            |> Enum.map(fn h ->
              rest = List.delete(names, h.name)

              %{
                name: h.name,
                loss: clean(rv - round_value(values, horses, rest, k)),
                unique: unique_alleles(carriers, h, names),
                headgear: sole_headgear(opts[:headgear] || [], h, horses, names),
                best: elem(best(values, horses, h, names), 0),
                score: h.score || 0
              }
            end)
            |> Enum.filter(&(allow or (&1.unique == [] and &1.headgear == [])))
            |> Enum.min_by(&{&1.loss, &1.best, &1.score}, fn -> nil end)

          case choice do
            nil -> {:halt, {picks, names}}
            c -> {:cont, {picks ++ [c], List.delete(names, c.name)}}
          end
        end
      end)

    %{
      picks: picks,
      round_value_after: round_value(values, horses, names, k),
      short: n - length(picks)
    }
  end

  # Every male x female pair's estimated next-foal value, once.
  defp pair_values(ctx, horses) do
    for s <- horses, s.sex == "male", d <- horses, d.sex == "female", into: %{} do
      {{s.name, d.name}, Expect.pair(ctx, s.states, d.states).value}
    end
  end

  # Sum of the k best mares' best matings among the horses in `names`.
  defp round_value(values, horses, names, k) do
    males = for h <- horses, h.sex == "male", h.name in names, do: h.name

    for(h <- horses, h.sex == "female", h.name in names, do: h)
    |> Enum.map(fn d -> males |> Enum.map(&values[{&1, d.name}]) |> Enum.max(fn -> 0.0 end) end)
    |> Enum.sort(:desc)
    |> Enum.take(k)
    |> Enum.sum()
  end

  # A horse's best mating with a horse of the other sex: {value, partner}.
  defp best(values, horses, h, names \\ nil) do
    for(
      o <- horses,
      o.sex != h.sex,
      o.sex in ["male", "female"],
      names == nil or o.name in names,
      do:
        {if(h.sex == "male", do: values[{h.name, o.name}], else: values[{o.name, h.name}]),
         o.name}
    )
    |> Enum.max(fn -> {0.0, nil} end)
  end

  # Wanted position -> names of horses carrying the wanted allele.
  # A sorted list, so results come out in position order.
  defp carriers(target, horses) do
    for i <- Enum.sort(target.stat_positions ++ target.switch.positions) do
      want = target.want[i]
      {i, {want, for(h <- horses, Target.carries?(want, :binary.at(h.states, i)), do: h.name)}}
    end
  end

  defp unique_alleles(carriers, h, names) do
    for {i, {want, cs}} <- carriers,
        h.name in cs,
        Enum.all?(cs, &(&1 == h.name or &1 not in names)),
        do: {i, want}
  end

  defp sole_headgear(headgear, h, horses, names) do
    carries = fn x, {i, want} -> Target.carries?(want, :binary.at(x.states, i)) end

    for c <- headgear,
        carries.(h, c),
        not Enum.any?(horses, &(&1.name != h.name and &1.name in names and carries.(&1, c))),
        do: elem(c, 0)
  end

  defp sex_unique_alleles(carriers, h, horses, names) do
    sex = Map.new(horses, &{&1.name, &1.sex})

    for {i, {want, cs}} <- carriers,
        h.name in cs,
        live = Enum.filter(cs, &(&1 in names)),
        Enum.all?(live, &(&1 == h.name or sex[&1] != h.sex)),
        do: {i, want}
  end
end

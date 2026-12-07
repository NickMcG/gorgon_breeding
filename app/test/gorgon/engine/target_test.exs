defmodule Gorgon.Engine.TargetTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{StatModel, Target}
  alias Gorgon.Fixtures
  alias Gorgon.Genetics.{GeneTable, Layout}

  @profile Gorgon.Species.Horse

  setup_all do
    params = Fixtures.model_params()
    %{params: params, target: Target.solve(@profile, params, "Standardbred")}
  end

  test "score: six stats capped at 100, Intelligence at 0.1" do
    assert Target.score(%{temperament: 120, toughness: 50, intelligence: 50, virility: nil}) ==
             100 + 50 + 5.0
  end

  test "no wanted state takes away from a stat", %{target: t} do
    effects = GeneTable.effects(@profile)

    for i <- t.stat_positions do
      refute match?({_, -1}, Target.effect_of(effects, i, t.want[i]))
    end
  end

  test "the breed's own switch is wanted dominant; it has no stat effect", %{target: t} do
    sw = Layout.range(@profile.layout(), 9)
    assert t.switch.positions == sw
    assert Enum.all?(sw, &(t.want[&1] == :expressed))
    assert t.switch.threshold == {12, 12}
    assert MapSet.disjoint?(MapSet.new(sw), MapSet.new(t.stat_positions))
  end

  test "ceilings: base + weight x plus positions; surplus = plus - needed", %{
    params: params,
    target: t
  } do
    for {stat, s} <- t.stats, s do
      {w, _} = Map.get(params.by_stat, stat, {params.positive, params.negative})
      assert s.minus == 0
      assert_in_delta s.raw, s.base + w * s.plus, 1.0e-9
      assert s.needed == max(0, ceil((s.cap - s.base) / w))
      assert s.surplus == s.plus - s.needed
    end

    # With the seed 15-horse fit, Temperament tops out at 98.5 (fit #3, the
    # active one in 2026-12, puts every ceiling above 100).
    assert_in_delta t.stats[:temperament].raw, 98.5, 0.05
    assert t.stats[:temperament].surplus < 0
  end

  test "a genome with every wanted state scores the maximum", %{params: params, target: t} do
    states =
      for i <- 0..(@profile.layout().total - 1), into: <<>> do
        case t.want[i] do
          :recessive -> "R"
          _ -> "D"
        end
      end

    p = Target.progress(@profile, t, states)
    assert p.met == p.total and p.fixed == p.total and p.unknown == 0

    stats = StatModel.predict(@profile, params, states, "Standardbred")

    best =
      Enum.reduce(t.stats, 0.0, fn {st, x}, acc ->
        acc + Target.score_weight(st) * min(x.raw, 100)
      end)

    assert_in_delta Target.score(stats), best, 1.0e-9
  end

  test "progress counts mixed as shown but not fixed; unknown separately", %{target: t} do
    [i | _] = for i <- t.stat_positions, t.want[i] == :expressed, do: i
    [j | _] = for j <- t.stat_positions, t.want[j] == :recessive, do: j
    base = :binary.copy("?", @profile.layout().total)

    states =
      base
      |> put(i, ?x)
      |> put(j, ?x)

    p = Target.progress(@profile, t, states)
    assert p.met == 1
    assert p.fixed == 0
    assert p.unknown == p.total - 2
  end

  test "what-if positions are fixed and their cost shows in the ceilings", %{params: params} do
    effects = GeneTable.effects(@profile)
    t = Target.solve(@profile, params, "Standardbred")

    # A wanted position flipped the other way loses its stat point.
    [i | _] = for i <- t.stat_positions, Target.effect_of(effects, i, t.want[i]) != nil, do: i
    {stat, 1} = Target.effect_of(effects, i, t.want[i])
    flipped = if t.want[i] == :expressed, do: :recessive, else: :expressed
    a = Target.solve(@profile, params, "Standardbred", assume: [{i, flipped}])

    assert a.stats[stat].plus < t.stats[stat].plus
    assert a.unconstrained == t.stats
  end

  test "rivals: breeds that may be checked first must stay below their threshold", %{
    params: params
  } do
    orders = [
      [{"Statehelm", 16, 18}, {"Standardbred", 12, 12}, {"Plateau Pony", 11, 17}],
      [{"Standardbred", 12, 12}, {"Statehelm", 15, 18}, {"Plateau Pony", 11, 17}],
      [{"Calico", 3, 20}, {"Statehelm", 18, 18}, {"Standardbred", 12, 12}]
    ]

    t = Target.solve(@profile, params, "Standardbred", orders: orders)
    assert t.rivals == [{"Calico", 2}, {"Statehelm", 15}]
    calico = Layout.range(@profile.layout(), 45)
    assert Enum.all?(calico, &(t.want[&1] == :recessive))
  end

  test "availability: alleles nobody carries, and what the stable can reach", %{
    params: params,
    target: t
  } do
    # One horse with every wanted allele except one position, held fixed the
    # other way.
    [i | _] = for i <- t.stat_positions, t.want[i] == :expressed, do: i

    states =
      for k <- 0..(@profile.layout().total - 1), into: <<>> do
        cond do
          k == i -> "R"
          t.want[k] == :recessive -> "R"
          true -> "D"
        end
      end

    av = Target.availability(@profile, params, t, [{"only", states}])
    assert av.missing == [i]
    {stat, _} = Target.effect_of(GeneTable.effects(@profile), i, :expressed)
    assert av.reachable[stat].plus == t.stats[stat].plus - 1
  end

  defp put(states, i, c),
    do:
      binary_part(states, 0, i) <> <<c>> <> binary_part(states, i + 1, byte_size(states) - i - 1)
end

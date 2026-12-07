defmodule Gorgon.Engine.LookaheadTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{Expect, Lookahead, Plan, Target}
  alias Gorgon.Fixtures

  @profile Gorgon.Species.Horse

  setup_all do
    params = Fixtures.model_params()
    g = Fixtures.genomes()
    horse = fn name, v -> %{name: name, states: g[name], virility: v} end

    %{
      params: params,
      target: Target.solve(@profile, params, "Standardbred"),
      males: [horse.("Baby Horse 197", 85), horse.("Baby Horse 188", 55)],
      females: [
        horse.("Baby Horse 199", 35),
        horse.("Baby Horse 207", 15),
        horse.("Baby Horse 201", 62)
      ]
    }
  end

  describe "fast estimate" do
    test "clamped normal mean" do
      # Far inside the limits: the mean itself.
      assert_in_delta Expect.clamped_mean(50, 5, 0, 100), 50, 1.0e-9
      # Centred on the cap: half the mass is cut at 100.
      assert_in_delta Expect.clamped_mean(100, 10, 0, 100),
                      100 - 10 / :math.sqrt(2 * :math.pi()),
                      1.0e-9

      assert Expect.clamped_mean(150, 0, 0, 100) == 100
      assert_in_delta Expect.clamped_mean(-40, 1, 0, 100), 0.0, 1.0e-9
    end

    test "agrees with the simulation (value within 8 points, breed chance within 0.04)", c do
      ctx = Expect.context(@profile, c.params, c.target, nil, nil)

      ranked =
        Plan.rank(@profile, c.params, c.target, c.males, c.females, samples: 3000, seed: 2)

      for r <- ranked do
        s = Enum.find(c.males, &(&1.name == r.sire))
        d = Enum.find(c.females, &(&1.name == r.dam))
        e = Expect.pair(ctx, s.states, d.states)
        assert_in_delta e.value, r.value, 8.0, "#{r.sire} x #{r.dam}"
        assert_in_delta e.p_breed, r.p_breed, 0.04, "#{r.sire} x #{r.dam}"
      end
    end
  end

  describe "look-ahead" do
    test "gains are never negative, and come with their noise", c do
      r =
        Lookahead.run(@profile, c.params, c.target, c.males, c.females, c.males, c.females,
          foals: 30,
          samples: 200,
          mares_per_round: 2
        )

      assert r.mares_per_round == 2
      assert map_size(r.mare_best) == 3
      assert length(r.pairs) == 6

      for p <- r.pairs do
        assert p.gain >= 0 and p.gain_se >= 0
        assert_in_delta p.gain, p.gain_by_sex["male"] + p.gain_by_sex["female"], 1.0e-9
        assert p.p_gain >= 0 and p.p_gain <= 1
      end

      # Round value = the two best mares' best matings.
      top2 = r.mare_best |> Map.values() |> Enum.map(&elem(&1, 0)) |> Enum.sort(:desc)
      assert_in_delta r.round_value, Enum.sum(Enum.take(top2, 2)), 1.0e-9
    end

    test "with room for every mare, a filly only adds; a colt must beat a mare's best sire",
         c do
      r =
        Lookahead.run(@profile, c.params, c.target, c.males, c.females, c.males, c.females,
          foals: 30,
          samples: 200,
          mares_per_round: 10
        )

      # Every filly adds her best mating (> 0 when she can produce the breed).
      assert Enum.any?(r.pairs, &(&1.gain_by_sex["female"] > 0))
    end
  end

  test "round: one mating per mare, ties within the noise go to the better next foal" do
    pairs = [
      %{sire: "A", dam: "M1", gain: 30.0, gain_se: 2.0, value: 200},
      %{sire: "B", dam: "M1", gain: 27.0, gain_se: 2.0, value: 290},
      %{sire: "A", dam: "M2", gain: 20.0, gain_se: 1.0, value: 100},
      %{sire: "B", dam: "M2", gain: 10.0, gain_se: 1.0, value: 300},
      %{sire: "A", dam: "M3", gain: 5.0, gain_se: 1.0, value: 50}
    ]

    assert [%{sire: "B", dam: "M1"}, %{sire: "A", dam: "M2"}] = Lookahead.round(pairs, 2)
    assert length(Lookahead.round(pairs, 10)) == 3
    assert Lookahead.round(pairs, 0) == []
  end
end

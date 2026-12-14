defmodule Gorgon.Engine.PlanTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer}
  alias Gorgon.Engine.{Plan, Target}
  alias Gorgon.Genetics.Offspring

  @profile Gorgon.Species.Horse
  @moduletag :tmp_dir

  describe "ranking (no database)" do
    setup do
      params = Fixtures.model_params()
      g = Fixtures.genomes()
      horse = fn name, v -> %{name: name, states: g[name], virility: v} end

      %{
        params: params,
        target: Target.solve(@profile, params, "Standardbred"),
        sires: [horse.("Baby Horse 197", 85), horse.("Baby Horse 188", 55)],
        dams: [horse.("Baby Horse 199", 35), horse.("Baby Horse 207", 15)]
      }
    end

    test "every pair, sorted by value = P(breed) x mean score", c do
      pairs =
        Plan.rank(@profile, c.params, c.target, c.sires, c.dams,
          samples: 300,
          best: %{"male" => 490, "female" => 330}
        )

      assert length(pairs) == 4
      values = Enum.map(pairs, & &1.value)
      assert values == Enum.sort(values, :desc)

      for p <- pairs, p.mean_score do
        assert_in_delta p.value, p.p_breed * p.mean_score, 1.0e-9
      end

      # 197 x 199: chances from the verified mating formulas (today's success base).
      p = Enum.find(pairs, &(&1.sire == "Baby Horse 197" and &1.dam == "Baby Horse 199"))
      assert p.mating == Gorgon.Engine.Mating.chances(85, 35)
      assert p.p_better["male"] <= 0.75 and p.p_better["female"] <= 0.25
    end

    test "same seed, same ranking", c do
      a = Plan.rank(@profile, c.params, c.target, c.sires, c.dams, samples: 200, seed: 3)
      b = Plan.rank(@profile, c.params, c.target, c.sires, c.dams, samples: 200, seed: 3)
      assert a == b
    end

    test "expected wanted positions are exact", c do
      # Two parents fixed in every wanted state: the foal is too.
      ideal =
        for i <- 0..(@profile.layout().total - 1), into: <<>> do
          if c.target.want[i] == :recessive, do: "R", else: "D"
        end

      total = length(c.target.stat_positions) + length(c.target.switch.positions)
      e = Plan.expected_positions(@profile, c.target, Offspring.distribution(ideal, ideal))
      assert e.met == total and e.fixed == total

      # One parent fixed the other way everywhere: every foal is mixed, which
      # shows dominant: wanted where dominant is wanted, never fixed.
      opposite =
        for <<ch <- ideal>>, into: <<>>, do: if(ch == ?R, do: "D", else: "R")

      e = Plan.expected_positions(@profile, c.target, Offspring.distribution(ideal, opposite))

      expressed =
        Enum.count(c.target.want, fn {i, w} ->
          w == :expressed and i in (c.target.stat_positions ++ c.target.switch.positions)
        end)

      assert e.fixed == 0.0
      assert e.met == expressed
    end
  end

  test "plan over the registry: legal pairs only, pregnant mares left out", %{tmp_dir: dir} do
    matings = Path.join(dir, "matings.csv")

    File.write!(matings, """
    date,sire,dam,result,success_chance,male_chance,foal,notes
    2026-12-04,Baby Horse 197,Baby Horse 199,pregnant,,,,
    2026-12-07,Baby Horse 226,Baby Horse 221,pending,,,,
    """)

    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv(), matings: matings)

    {:ok, r} =
      Engine.plan(sires: ["Baby Horse 197", "Baby Horse 226"], samples: 100)

    assert r.pregnant == ["Baby Horse 199", "Baby Horse 221"]
    refute Enum.any?(r.pairs, &(&1.dam in ["Baby Horse 199", "Baby Horse 221"]))
    assert Enum.all?(r.pairs, &(&1.sire in ["Baby Horse 197", "Baby Horse 226"]))
    assert {score, "Baby Horse 197"} = r.best["male"]
    assert_in_delta score, 75 + 49 + 82 + 94 + 100 + 85 + 5.1, 1.0e-9
  end
end

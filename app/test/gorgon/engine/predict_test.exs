defmodule Gorgon.Engine.PredictTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{Predict, StatModel}
  alias Gorgon.Fixtures
  alias Gorgon.Genetics.{GeneTable, Offspring}
  alias Gorgon.Species.Horse

  @params Fixtures.model_params()

  test "same seed, same result; simulated Standardbred share agrees with the exact value" do
    g = Fixtures.genomes()

    a =
      Predict.pair(Horse, @params, g["Baby Horse 188"], g["Baby Horse 199"],
        samples: 4000,
        seed: 3
      )

    assert a ==
             Predict.pair(Horse, @params, g["Baby Horse 188"], g["Baby Horse 199"],
               samples: 4000,
               seed: 3
             )

    exact = a.exact["Standardbred"]
    simulated = Enum.find(a.breeds, &(&1.name == "Standardbred")).p
    assert exact > 0.3 and exact < 0.7
    assert_in_delta simulated, exact, 0.03
    assert a.guess.basis in [:rule, :guess]
  end

  test "197 x 201 is always Standardbred (197 carries D at 15 of 20 CR 9 positions)" do
    g = Fixtures.genomes()
    r = Predict.pair(Horse, @params, g["Baby Horse 197"], g["Baby Horse 201"], samples: 500)
    assert r.exact["Standardbred"] == 1.0
    assert [%{name: "Standardbred", p: 1.0, basis: :rule}] = r.breeds
  end

  # Verified rule (inheritance is 50/50 per position, independent): across
  # every real foal and stat, the foal's stat gene score, standardised
  # against the exact distribution from its parents, should look like a
  # standard normal sample.
  test "inheritance is calibrated on the six real foals" do
    g = Fixtures.genomes()
    effects = GeneTable.effects(Horse)
    w = %{1 => 4.13, -1 => -3.31}

    zs =
      for {foal, sire, dam, breed} <- Fixtures.foals(), stat <- Horse.stats() do
        dist = Offspring.distribution(g[sire], g[dam])
        positions = StatModel.active_positions(Horse, breed)

        score = fn i, c ->
          case StatModel.effect(Horse, effects, i, c) do
            {^stat, sign} -> w[sign]
            _ -> 0.0
          end
        end

        {mean, var} =
          Enum.reduce(positions, {0.0, 0.0}, fn i, {m, v} ->
            {pd, px, pr} = elem(dist, i)
            vals = [{pd, score.(i, ?D)}, {px, score.(i, ?x)}, {pr, score.(i, ?R)}]
            mu = Enum.sum(for {p, x} <- vals, do: p * x)
            {m + mu, v + Enum.sum(for {p, x} <- vals, do: p * x * x) - mu * mu}
          end)

        actual = Enum.sum(for i <- positions, do: score.(i, :binary.at(g[foal], i)))
        (actual - mean) / :math.sqrt(var)
      end

    n = length(zs)
    mean = Enum.sum(zs) / n
    sd = :math.sqrt(Enum.sum(for z <- zs, do: (z - mean) * (z - mean)) / (n - 1))
    assert n == 42
    assert abs(mean) < 0.4, "mean z #{mean}"
    assert sd > 0.7 and sd < 1.3, "sd z #{sd}"
  end
end

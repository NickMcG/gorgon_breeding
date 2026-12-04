defmodule Gorgon.Genetics.OffspringTest do
  use ExUnit.Case, async: true

  alias Gorgon.Fixtures
  alias Gorgon.Genetics.Offspring

  # The six-cross table from the design doc.
  test "cross probabilities match the six-cross table exactly" do
    p = &Offspring.pass_d(&1, 0.5)
    assert Offspring.cross(p.(?D), p.(?D)) == {1.0, 0.0, 0.0}
    assert Offspring.cross(p.(?D), p.(?R)) == {0.0, 1.0, 0.0}
    assert Offspring.cross(p.(?D), p.(?x)) == {0.5, 0.5, 0.0}
    assert Offspring.cross(p.(?x), p.(?x)) == {0.25, 0.5, 0.25}
    assert Offspring.cross(p.(?x), p.(?R)) == {0.0, 0.5, 0.5}
    assert Offspring.cross(p.(?R), p.(?R)) == {0.0, 0.0, 1.0}
  end

  test "every position's distribution sums to 1" do
    g = Fixtures.genomes()
    dist = Offspring.distribution(g["Baby Horse 197"], g["Wild Horse Cl Female"])

    for {d, x, r} <- Tuple.to_list(dist), do: assert_in_delta(d + x + r, 1.0, 1.0e-12)
  end

  test "unknown parent positions use the population prior" do
    priors = Offspring.priors(["DR", "xR", "??"], 2)
    assert priors == {0.75, 0.0}
    assert Offspring.distribution("?R", "DR", priors) == {{0.75, 0.25, 0.0}, {0.0, 0.0, 1.0}}
  end

  test "expected mixed positions match real foals" do
    g = Fixtures.genomes()
    dist = Offspring.distribution(g["Baby Horse 188"], g["Baby Horse 220"])
    assert_in_delta Offspring.expected_mixed(dist), 386.0, 0.01
    # 223, the real foal of this pair, has exactly 386 mixed positions.
    assert Gorgon.Genetics.Genome.count(g["Baby Horse 223"], ?x) == 386
  end
end

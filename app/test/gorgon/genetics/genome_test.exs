defmodule Gorgon.Genetics.GenomeTest do
  use ExUnit.Case, async: true

  alias Gorgon.Genetics.Genome

  test "a newer snapshot only fills unknown positions" do
    old = "D?x?R"
    new = "DRx?R"
    assert Genome.compatible?(old, new)
    assert Genome.merge(old, new) == "DRx?R"
    assert Genome.unknown_count(Genome.merge(old, new)) == 1
  end

  test "known positions that differ are conflicts" do
    assert Genome.conflicts("DRx?", "DDx?") == [1]
    assert Genome.conflicts("DRx?", "????") == []
  end

  test "put overlays states by index" do
    assert Genome.put(Genome.unknown(5), [{0, "D"}, {4, "x"}]) == "D???x"
  end
end

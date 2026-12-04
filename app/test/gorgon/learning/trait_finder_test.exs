defmodule Gorgon.Learning.TraitFinderTest do
  use ExUnit.Case, async: true

  alias Gorgon.Learning.TraitFinder

  # Four positions, one block.
  defp trial(states, present),
    do: %{horse: states, present: present, states: states, blocks: %{"b" => [0, 1, 2, 3]}}

  defp alive(result, rule),
    do: Enum.any?(result.singles ++ result.pairs ++ result.counts, &(&1.rule == rule))

  test "a failure rules out what it satisfies; unknowns rule out nothing" do
    r = TraitFinder.run([trial("DR?x", false)])

    refute alive(r, {:single, 0, :expressed})
    refute alive(r, {:single, 1, :recessive})
    assert alive(r, {:single, 0, :recessive})
    # Position 2 is unknown: both rules survive.
    assert alive(r, {:single, 2, :expressed})
    assert alive(r, {:single, 2, :recessive})
    # x expresses dominant: rules out "3 expressed", keeps "3 recessive".
    refute alive(r, {:single, 3, :expressed})
    assert alive(r, {:single, 3, :recessive})
  end

  test "a success rules out what it fails" do
    r = TraitFinder.run([trial("DRRD", true), trial("DDRD", false)])

    # Only "1 recessive" separates the success from the failure.
    assert alive(r, {:single, 1, :recessive})
    refute alive(r, {:single, 0, :expressed})
    refute alive(r, {:single, 2, :recessive})
  end

  test "count rules: failures set a floor" do
    r = TraitFinder.run([trial("DDDR", false), trial("DRRR", false)], pairs: false)
    assert TraitFinder.count_floors(r.counts)[{"b", :expressed}] == {4, 4}
    assert TraitFinder.count_floors(r.counts)[{"b", :recessive}] == {4, 4}
  end

  test "pairs survive unless a failure has both" do
    r = TraitFinder.run([trial("DDRR", false)])
    refute alive(r, {:pair, {0, :expressed}, {1, :expressed}})
    assert alive(r, {:pair, {0, :expressed}, {1, :recessive}})
  end

  test "rules only apply where the trial has the positions" do
    other = %{horse: "o", present: false, states: "DDDD", blocks: %{"c" => [0]}}
    r = TraitFinder.run([trial("RRRR", false), other], pairs: false)
    # `other` knows only position 0, so it can't rule out position 1 rules.
    assert alive(r, {:single, 1, :expressed})
    refute alive(r, {:single, 0, :expressed})
  end

  test "carriers need the allele" do
    hs = [{"a", "DR"}, {"b", "xR"}, {"c", "RR"}]
    assert TraitFinder.carriers(0, :recessive, hs) == ["b", "c"]
    assert TraitFinder.carriers(0, :expressed, hs) == ["a", "b"]
  end
end

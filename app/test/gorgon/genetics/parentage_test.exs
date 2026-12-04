defmodule Gorgon.Genetics.ParentageTest do
  use ExUnit.Case, async: true

  alias Gorgon.Fixtures
  alias Gorgon.Genetics.Parentage

  # The six-cross table from the design doc (D, x, R per parent).
  @table %{
    {?D, ?D} => [?D],
    {?D, ?R} => [?x],
    {?D, ?x} => [?D, ?x],
    {?x, ?x} => [?D, ?x, ?R],
    {?x, ?R} => [?x, ?R],
    {?R, ?R} => [?R]
  }

  test "possible?/3 agrees with the six-cross table in both parent orders" do
    for {{a, b}, children} <- @table, {s, d} <- [{a, b}, {b, a}], c <- [?D, ?x, ?R] do
      assert Parentage.possible?(c, s, d) == c in children, "#{[c]} from #{[s]} x #{[d]}"
    end
  end

  test "unknown never conflicts" do
    assert Parentage.possible?(??, ?D, ?D)
    assert Parentage.possible?(?R, ??, ?D) == true
  end

  # Verified rule: a zero-conflict pair identifies parents. Among Nick's 19
  # full genomes, each confirmed foal has exactly one zero-conflict pair (its
  # real parents) and no other horse has any.
  test "zero-conflict pairs identify the confirmed parents and nothing else" do
    genomes = Fixtures.genomes()
    sexes = Fixtures.sexes()
    sires = for {n, s} <- genomes, sexes[n] == "male", do: {n, s}
    dams = for {n, s} <- genomes, sexes[n] == "female", do: {n, s}

    found =
      for {name, states} <- genomes,
          pair <- Parentage.suggest({name, states}, sires, dams),
          into: %{},
          do: {name, pair}

    assert found == %{
             "Baby Horse 220" => {"Baby Horse 188", "Baby Horse 207"},
             "Baby Horse 221" => {"Baby Horse 188", "Wild Horse St Female"},
             "Baby Horse 223" => {"Baby Horse 188", "Baby Horse 220"},
             "Baby Horse 224" => {"Baby Horse 188", "Baby Horse 221"},
             "Baby Horse 225" => {"Baby Horse 188", "Baby Horse 199"},
             "Baby Horse 226" => {"Baby Horse 197", "Baby Horse 201"}
           }

    for {child, _} <- genomes do
      assert length(Parentage.suggest({child, genomes[child]}, sires, dams)) <= 1
    end
  end
end

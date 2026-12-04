defmodule Gorgon.Engine.BreedRuleTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.BreedRule
  alias Gorgon.Fixtures
  alias Gorgon.Importer.CSV
  alias Gorgon.Species.Horse

  # Verified rule: Standardbred is checked first and wins at >= 12 of 20
  # D-or-x on CR 9. Checked on every labelled horse: the 19 full genomes and
  # the released horses in selector_combos.csv.
  test "Standardbred threshold 12 of 20 fits every full genome" do
    breeds = Fixtures.genomes() |> Map.keys() |> Map.new(&{&1, Fixtures.breed(&1)})

    for {name, states} <- Fixtures.genomes() do
      sb? = BreedRule.switch_count(Horse, states, Horse.breed("Standardbred")) >= 12
      assert sb? == (breeds[name] == "Standardbred"), name
      {guess, basis} = BreedRule.classify(Horse, states)
      if sb?, do: assert({guess, basis} == {"Standardbred", :rule})
    end
  end

  test "Standardbred threshold fits the labelled selector rows (unknowns as bounds)" do
    [header | rows] =
      Fixtures.tracking_dir()
      |> Path.join("selector_combos.csv")
      |> File.read!()
      |> CSV.parse_string(skip_headers: false)

    rows = Enum.map(rows, &(Enum.zip(header, &1) |> Map.new()))
    labelled = Enum.filter(rows, &(&1["notes"] in Enum.map(Horse.breeds(), fn b -> b.name end)))
    assert length(labelled) >= 30

    for r <- labelled do
      cr9 = String.graphemes(r["Standardbred"])
      low = Enum.count(cr9, &(&1 in ["D", "x"]))
      high = low + Enum.count(cr9, &(&1 == "?"))

      if r["notes"] == "Standardbred",
        do: assert(high >= 12, "#{r["example_name"]}: at most #{high}"),
        else: assert(low < 12, "#{r["example_name"]}: at least #{low}")
    end
  end

  test "the guess is labelled and goes to the highest remaining switch count" do
    counts =
      Map.new(Horse.breeds(), &{&1.name, 0})
      |> Map.merge(%{"Standardbred" => 11, "Statehelm" => 14, "Calico" => 14})

    assert BreedRule.classify_counts(Horse, counts) == {"Statehelm", :guess}

    assert BreedRule.classify_counts(Horse, %{counts | "Standardbred" => 12}) ==
             {"Standardbred", :rule}
  end

  test "p_at_least is the exact Poisson-binomial tail" do
    assert_in_delta BreedRule.p_at_least([0.5, 0.5], 1), 0.75, 1.0e-12
    assert_in_delta BreedRule.p_at_least([0.5, 0.5, 0.5], 2), 0.5, 1.0e-12
    assert BreedRule.p_at_least([1.0, 0.0], 2) == 0.0
    assert_in_delta BreedRule.p_at_least([0.2, 0.9, 0.6], 0), 1.0, 1.0e-12
  end
end

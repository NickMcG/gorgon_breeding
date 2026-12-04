defmodule Gorgon.Engine.StatModelTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.StatModel
  alias Gorgon.Fixtures
  alias Gorgon.Genetics.GeneTable
  alias Gorgon.Species.Horse

  @params Fixtures.model_params()

  # First prospective test (CLAUDE.md): predicted from the foals' genomes
  # before their stats were seen. The seed fit uses rounded bases, so 1 point
  # of rounding difference is allowed.
  test "reproduces the recorded 225 and 226 predictions" do
    g = Fixtures.genomes()

    expected = %{
      "Baby Horse 225" => {"Plateau Pony", [0, 37, 63, 57, 80, 33, 48]},
      "Baby Horse 226" => {"Standardbred", [59, 48, 70, 78, 87, 47, 75]}
    }

    for {name, {breed, values}} <- expected do
      pred = StatModel.predict(Horse, @params, g[name], breed)

      for {stat, v} <- Enum.zip(Horse.stats(), values),
          do:
            assert(
              abs(round(pred[stat]) - v) <= 1,
              "#{name} #{stat}: #{round(pred[stat])} vs #{v}"
            )
    end
  end

  test "typical error over Nick's horses stays at or below 4 points" do
    g = Fixtures.genomes()

    errors =
      for {name, states} <- g,
          obs = Fixtures.observation(name),
          obs["breed"],
          pred = StatModel.predict(Horse, @params, states, obs["breed"]),
          stat <- Horse.stats(),
          actual = obs[Atom.to_string(stat)],
          actual != nil and actual > 0 and actual < 100,
          pred[stat] != nil,
          do: actual - pred[stat]

    rmse = :math.sqrt(Enum.sum(Enum.map(errors, &(&1 * &1))) / length(errors))
    assert length(errors) >= 100
    assert rmse <= 4.0, "rmse #{rmse}"
  end

  test "Plateau Pony Temperament is capped at 30 and floored at 0" do
    assert StatModel.value(@params, "Plateau Pony", :temperament, {30, 0}) == 30
    assert StatModel.value(@params, "Plateau Pony", :temperament, {0, 0}) == 0
    assert StatModel.value(@params, "Standardbred", :friendliness, {30, 0}) == 100
  end

  test "breeds without a base give nil, not a guess" do
    assert StatModel.value(@params, "Calico", :intelligence, {5, 0}) == nil
    assert StatModel.value(@params, "Kurbone", :toughness, {5, 0}) == nil
  end

  test "gene effects parse from Nick's JSON" do
    effects = GeneTable.effects(Horse)
    assert tuple_size(effects) == 1576
    stats = Map.new(Horse.stats(), &{Atom.to_string(&1), &1})
    assert GeneTable.parse("Enthusiasm+", stats) == {:enthusiasm, 1}
    assert GeneTable.parse("Virility-", stats) == {:virility, -1}
    assert GeneTable.parse("None", stats) == nil
    assert_raise ArgumentError, fn -> GeneTable.parse("Ferocity+", stats) end
  end
end

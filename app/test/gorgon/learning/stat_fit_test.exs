defmodule Gorgon.Learning.StatFitTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.StatModel
  alias Gorgon.Fixtures
  alias Gorgon.Learning.StatFit
  alias Gorgon.Species.Horse

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a

  # Horses generated from known parameters, with one breed whose
  # Temperament always shows 0 (like Plateau Ponies).
  defp synthetic do
    bases = %{"A" => 20, "B" => 40}

    for i <- 1..12 do
      breed = if rem(i, 2) == 0, do: "A", else: "B"

      counts =
        Map.new(@stats, fn s -> {s, {rem(i * 7 + :erlang.phash2(s), 9), rem(i * 3, 5)}} end)

      values =
        Map.new(counts, fn {s, {p, n}} ->
          raw = bases[breed] + 4.0 * p - 3.0 * n
          raw = if breed == "B" and s == :temperament, do: raw - 80, else: raw
          {s, raw |> max(0) |> min(100) |> round()}
        end)

      %{horse: "h#{i}", breed: breed, counts: counts, values: values}
    end
  end

  test "recovers the weights from noiseless horses" do
    fit = StatFit.fit(synthetic())
    assert_in_delta fit.params["weights"]["positive"], 4.0, 0.05
    assert_in_delta fit.params["weights"]["negative"], 3.0, 0.05
    assert fit.error < 0.5
  end

  test "an all-zero base is reported as an upper limit consistent with every reading" do
    fit = StatFit.fit(synthetic())

    assert %{"breed" => "B", "stat" => "temperament", "limit" => "at_most"} in fit.params[
             "bounded_bases"
           ]

    model = StatModel.params(fit.params)

    for h <- synthetic(), h.breed == "B" do
      assert StatModel.value(model, "B", :temperament, h.counts.temperament) == 0
    end
  end

  test "the single-weight variant uses one weight for both signs" do
    %{params: %{"weights" => w}} = StatFit.fit(synthetic(), variant: :single)
    assert w["positive"] == w["negative"]
  end

  test "per-stat variants give each stat its own weights" do
    data = synthetic()
    %{params: %{"weights" => %{"by_stat" => by_stat}}} = StatFit.fit(data, variant: :per_stat)
    assert map_size(by_stat) == 7
    assert_in_delta by_stat["friendliness"]["positive"], 4.0, 0.05
    assert_in_delta by_stat["friendliness"]["negative"], 3.0, 0.05

    %{params: %{"weights" => %{"by_stat" => single}}} =
      StatFit.fit(data, variant: :per_stat_single)

    for {_, w} <- single, do: assert(w["positive"] == w["negative"])
  end

  test "the stat model uses per-stat weights when a fit has them" do
    params =
      StatModel.params(%{
        "weights" => %{"by_stat" => %{"virility" => %{"positive" => 5.0, "negative" => 2.0}}},
        "bases" => %{"A" => %{"virility" => 10, "toughness" => 10}}
      })

    assert StatModel.value(params, "A", :virility, {2, 1}) == 18.0
  end

  defp fixture_dataset do
    genomes = Fixtures.genomes()

    for {name, states} <- genomes,
        obs = Fixtures.observation(name),
        obs && obs["breed"] != "" && obs["temperament"] do
      %{
        horse: name,
        breed: obs["breed"],
        counts: StatModel.counts(Horse, states, obs["breed"]),
        values: Map.new(@stats, &{&1, obs[Atom.to_string(&1)]})
      }
    end
  end

  # Nick's 17 horses with stats as of 2026-12-03.
  test "on Nick's horses the refit fits at least as well as the seed fit" do
    data = fixture_dataset()
    assert length(data) == 17

    caps = %{"Plateau Pony" => %{"temperament" => 30}}
    seed = Fixtures.model_params()
    fit = StatFit.fit(data, caps: caps)

    assert fit.error <= StatFit.error(seed, data, caps: caps)
    assert fit.params["weights"]["positive"] > 3.5 and fit.params["weights"]["positive"] < 5.0
    assert fit.params["weights"]["negative"] > 2.5 and fit.params["weights"]["negative"] < 4.5
  end

  test "out-of-sample error is larger than in-sample and still small" do
    data = fixture_dataset()
    caps = %{"Plateau Pony" => %{"temperament" => 30}}
    fit = StatFit.fit(data, caps: caps)
    loo = StatFit.leave_one_out(data, caps: caps)

    assert loo.error > fit.error
    assert loo.error < 6.0
    # Calico and Blanketed have one horse each: unpredictable without it.
    assert loo.unpredictable == 14
  end
end

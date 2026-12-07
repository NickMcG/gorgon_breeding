defmodule Gorgon.Engine.Plan do
  @moduledoc """
  One-generation pair ranking (species-generic). Each pair's foals are
  simulated (`Gorgon.Engine.Predict`) and scored with `Target.score/1`;
  foals of another breed than the target's score 0.

  Per pair:

    * `value`: expected score of the next foal (0 when not the target breed);
      the ranking key
    * `p_breed`, `mean_score` (of target-breed foals), `p90_score`
    * `p_better`: chance the next foal is a target-breed colt (filly) that
      beats the best recorded score of its sex, using the game's male chance
    * `met` / `fixed`: expected wanted positions the foal shows / breeds
      true (exact, from the per-position distribution)
    * `mating`: the game's success and male chances (nil if a stat is missing)
  """

  alias Gorgon.Engine.{Mating, Predict, Target}

  @default_samples 2_000

  @doc """
  `sires` and `dams` are `[%{name, states, virility}]`. Options: `:samples`,
  `:seed`, `:priors`, `:breed_orders`, `:best` (`%{"male" => score,
  "female" => score}`, the best recorded target-breed scores).
  """
  def rank(profile, params, target, sires, dams, opts \\ []) do
    samples = opts[:samples] || @default_samples
    best = opts[:best] || %{}

    predict_opts =
      [samples: samples, seed: opts[:seed] || 1, keep_samples: true]
      |> Keyword.put(:priors, opts[:priors])
      |> Keyword.put(:breed_orders, opts[:breed_orders])

    for sire <- sires, dam <- dams do
      r = Predict.pair(profile, params, sire.states, dam.states, predict_opts)
      evaluate(profile, target, sire, dam, r, samples, best)
    end
    |> Enum.sort_by(&{-&1.value, &1.sire, &1.dam})
  end

  defp evaluate(profile, target, sire, dam, r, samples, best) do
    scores =
      for {breed, stats} <- r.foals, breed == target.breed, do: Target.score(stats)

    mating = Mating.chances(sire.virility, dam.virility)
    p_male = if mating, do: mating.male / 100, else: 0.5
    sorted = Enum.sort(scores)

    %{
      sire: sire.name,
      dam: dam.name,
      value: Enum.sum(scores) / samples,
      p_breed: length(scores) / samples,
      mean_score: if(scores == [], do: nil, else: Enum.sum(scores) / length(scores)),
      p90_score: if(sorted == [], do: nil, else: Enum.at(sorted, trunc(0.9 * length(sorted)))),
      p_better: %{
        "male" => p_male * share_above(scores, best["male"], samples),
        "female" => (1 - p_male) * share_above(scores, best["female"], samples)
      },
      mating: mating,
      expected: expected_positions(profile, target, r.dist)
    }
  end

  # Share of all simulated foals that are target-breed and score above `bar`
  # (any target-breed foal when there is no bar yet).
  defp share_above(scores, nil, samples), do: length(scores) / samples
  defp share_above(scores, bar, samples), do: Enum.count(scores, &(&1 > bar)) / samples

  @doc """
  Expected wanted positions a foal shows and has fixed, from the exact
  per-position distribution `{pD, px, pR}`.
  """
  def expected_positions(profile, target, dist) do
    mixed_dom = profile.mixed_expresses_dominant?()

    Enum.reduce(target.stat_positions ++ target.switch.positions, %{met: 0.0, fixed: 0.0}, fn i,
                                                                                              acc ->
      {d, x, r} = elem(dist, i)

      {met, fixed} =
        case target.want[i] do
          :expressed -> {d + if(mixed_dom, do: x, else: 0.0), d}
          :recessive -> {r + if(mixed_dom, do: 0.0, else: x), r}
        end

      %{met: acc.met + met, fixed: acc.fixed + fixed}
    end)
  end
end

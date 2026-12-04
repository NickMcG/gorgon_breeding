defmodule Gorgon.Engine.BreedRule do
  @moduledoc """
  Breed from switch chromosomes. Verified (all labelled horses): breeds with
  a known priority and threshold are checked in priority order; the first
  whose switch has at least `threshold` dominant-expressing positions wins
  (`:rule`). So far only Standardbred: 12 of 20, checked first.

  Beyond that the order and thresholds are unknown, so the result is a
  labelled `:guess`: the remaining breed with the highest dominant-expressing
  count (ties go to the earlier breed).

  When a breed fit is active (`Gorgon.Learning.BreedOrder`: every priority
  order and threshold range consistent with the labelled horses), pass its
  orders instead: the result is `:rule` only when every feasible order and
  threshold gives the same breed. Correction (2026-12-04): the data does not
  show Standardbred is checked first; Statehelm or Calico may come before it.
  """

  alias Gorgon.Learning.BreedOrder

  alias Gorgon.Genetics.Layout

  def expressed?(profile, ?x), do: profile.mixed_expresses_dominant?()
  def expressed?(_profile, ?D), do: true
  def expressed?(_profile, _), do: false

  def switch_count(profile, states, breed) do
    profile.layout()
    |> Layout.chromosome_states(states, breed.switch_chromosome)
    |> :binary.bin_to_list()
    |> Enum.count(&expressed?(profile, &1))
  end

  def ruled_breeds(profile) do
    profile.breeds()
    |> Enum.filter(&(&1.priority && &1.threshold))
    |> Enum.sort_by(& &1.priority)
  end

  @doc "`{breed_name, :rule | :guess}` for a genome (unknowns count as not expressed)."
  def classify(profile, states) do
    counts = Map.new(profile.breeds(), &{&1.name, switch_count(profile, states, &1)})
    classify_counts(profile, counts)
  end

  @doc """
  Same as `classify/2`, from `%{breed_name => count}`. With `orders` from an
  active breed fit, a breed is `:rule` only when certain under every
  feasible order; otherwise the `:guess` is the breed most orders give with
  mid-range thresholds (falling back to the highest count).
  """
  def classify_counts(profile, counts, orders \\ nil)

  def classify_counts(profile, counts, orders) when is_list(orders) and orders != [] do
    case BreedOrder.certain_breed(orders, counts) do
      nil -> {BreedOrder.likely_breed(orders, counts) || highest(profile, counts), :guess}
      breed -> {breed, :rule}
    end
  end

  def classify_counts(profile, counts, _no_orders) do
    ruled = ruled_breeds(profile)

    case Enum.find(ruled, &(counts[&1.name] >= &1.threshold)) do
      %{name: name} ->
        {name, :rule}

      nil ->
        ruled_names = Enum.map(ruled, & &1.name)

        profile.breeds()
        |> Enum.reject(&(&1.name in ruled_names))
        |> Enum.with_index()
        |> Enum.max_by(fn {b, i} -> {counts[b.name], -i} end)
        |> then(fn {b, _} -> {b.name, :guess} end)
    end
  end

  defp highest(profile, counts) do
    profile.breeds()
    |> Enum.with_index()
    |> Enum.max_by(fn {b, i} -> {counts[b.name], -i} end)
    |> then(fn {b, _} -> b.name end)
  end

  @doc """
  Exact chance that independent positions with expression chances `probs`
  reach at least `k` (Poisson-binomial).
  """
  def p_at_least(probs, k) do
    probs
    |> Enum.reduce([1.0], fn p, dist ->
      Enum.zip_with([0.0 | dist], dist ++ [0.0], fn shifted, same ->
        shifted * p + same * (1 - p)
      end)
    end)
    |> Enum.drop(k)
    |> Enum.sum()
  end
end

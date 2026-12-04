defmodule Gorgon.Engine.StatModel do
  @moduledoc """
  Verified form (15-horse fit, typical error 3.5):

      stat = clamp(floor, cap, base[breed][stat] + w+ * n+ - w- * n-)

  n+ / n- count active positive / negative genes for the stat on the
  universal chromosomes plus the active breed's four. A position applies its
  dominant effect when D (or x, if mixed expresses dominant), else its
  recessive effect. `cap` is the breed cap if any, else the ceiling.
  Weights are global, or per stat when the fit has `weights.by_stat`.
  Parameters come from a `model_fits` row.
  """

  alias Gorgon.Engine.BreedRule
  alias Gorgon.Genetics.{GeneTable, Layout}

  @doc "Parameters from a model fit's JSON `params` (string keys) to atoms."
  def params(%{"weights" => w, "bases" => bases} = p, error \\ 0.0) do
    %{
      error: error || 0.0,
      positive: w["positive"],
      negative: w["negative"],
      by_stat:
        Map.new(w["by_stat"] || %{}, fn {s, sw} ->
          {stat_atom(s), {sw["positive"], sw["negative"]}}
        end),
      floor: p["floor"] || 0,
      ceiling: p["ceiling"] || 100,
      bases: atomize(bases),
      caps: atomize(p["caps"] || %{})
    }
  end

  defp atomize(by_breed),
    do:
      Map.new(by_breed, fn {b, stats} ->
        {b, Map.new(stats, fn {s, v} -> {stat_atom(s), v} end)}
      end)

  # Fits are the app's own data, so creating the atom is safe; using
  # to_existing_atom here failed when no loaded module had used the stat
  # name yet (seen in tests that build params at compile time).
  defp stat_atom(s), do: String.to_atom(s)

  @doc "Global indices whose genes count toward stats for `breed`."
  def active_positions(profile, breed_name) do
    breed = Enum.find(profile.breeds(), &(&1.name == breed_name))
    layout = profile.layout()
    Enum.flat_map(profile.universal_chromosomes() ++ breed.chromosomes, &Layout.range(layout, &1))
  end

  @doc "`{stat, sign}` applied by `state` at `index`, or nil."
  def effect(profile, effects, index, state) do
    {dom, rec} = elem(effects, index)
    if BreedRule.expressed?(profile, state), do: dom, else: rec
  end

  @doc "`%{stat => {n_pos, n_neg}}` for a genome under a breed. Unknown positions add nothing."
  def counts(profile, states, breed_name) do
    effects = GeneTable.effects(profile)
    zero = Map.new(profile.stats(), &{&1, {0, 0}})

    profile
    |> active_positions(breed_name)
    |> Enum.reduce(zero, fn i, acc ->
      case :binary.at(states, i) do
        ?? -> acc
        c -> add(acc, effect(profile, effects, i, c))
      end
    end)
  end

  def add(acc, nil), do: acc
  def add(acc, {stat, 1}), do: Map.update!(acc, stat, fn {p, n} -> {p + 1, n} end)
  def add(acc, {stat, -1}), do: Map.update!(acc, stat, fn {p, n} -> {p, n + 1} end)

  @doc """
  Stat value, or nil when the breed has no base for it. `noise` is added
  before clamping (the simulation uses it for the model's own error).
  """
  def value(params, breed_name, stat, {n_pos, n_neg}, noise \\ 0.0) do
    case get_in(params.bases, [breed_name, stat]) do
      nil ->
        nil

      base ->
        cap = get_in(params.caps, [breed_name, stat]) || params.ceiling
        {w_pos, w_neg} = Map.get(params.by_stat, stat, {params.positive, params.negative})

        (base + w_pos * n_pos - w_neg * n_neg + noise)
        |> max(params.floor)
        |> min(cap)
    end
  end

  @doc "`%{stat => value | nil}` for a genome shown as `breed_name`."
  def predict(profile, params, states, breed_name) do
    profile
    |> counts(states, breed_name)
    |> Map.new(fn {stat, c} -> {stat, value(params, breed_name, stat, c)} end)
  end
end

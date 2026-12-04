defmodule Gorgon.Genetics.GeneTable do
  @moduledoc """
  In-memory gene effects for a profile, read from its gene definition JSON
  and cached. Each position maps to its dominant and recessive effect,
  `{stat, +1 | -1}` or nil (from strings like `"Enthusiasm+"`).
  """

  alias Gorgon.Genetics.Layout

  def effects(profile) do
    key = {__MODULE__, profile}

    case :persistent_term.get(key, nil) do
      nil ->
        table = build(profile)
        :persistent_term.put(key, table)
        table

      table ->
        table
    end
  end

  defp build(profile) do
    layout = profile.layout()
    stats = Map.new(profile.stats(), &{Atom.to_string(&1), &1})

    rows =
      profile.genes_dir()
      |> Path.join("*.json")
      |> Path.wildcard()
      |> Enum.flat_map(&(&1 |> File.read!() |> Jason.decode!()))

    by_index =
      Map.new(rows, fn row ->
        {:ok, i} = Layout.index_of_coord(layout, row["gene"])
        {i, {parse(row["effectDominant"], stats), parse(row["effectRecessive"], stats)}}
      end)

    if map_size(by_index) != layout.total,
      do:
        raise(
          "gene table for #{profile.name()} has #{map_size(by_index)} positions, expected #{layout.total}"
        )

    List.to_tuple(for i <- 0..(layout.total - 1), do: Map.fetch!(by_index, i))
  end

  @doc false
  def parse(effect, _stats) when effect in [nil, "", "None"], do: nil

  def parse(effect, stats) do
    {name, sign} = String.split_at(effect, -1)

    stat =
      Map.get(stats, String.downcase(name)) ||
        raise ArgumentError, "unknown stat in gene effect #{inspect(effect)}"

    case sign do
      "+" -> {stat, 1}
      "-" -> {stat, -1}
      _ -> raise ArgumentError, "bad gene effect #{inspect(effect)}"
    end
  end
end

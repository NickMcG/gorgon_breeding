defmodule Gorgon.Importer.Genes do
  @moduledoc """
  Loads a profile's gene definitions (Nick's JSON: gene, effectDominant,
  effectRecessive, appearance, breed, notes) and its breeds.
  """

  alias Gorgon.Genetics.Layout
  alias Gorgon.Importer.Report
  alias Gorgon.Registry.{Breed, Gene}
  alias Gorgon.Repo

  def load(profile, report \\ Report.new()) do
    layout = profile.layout()

    with {:ok, rows} <- read_rows(profile.genes_dir()),
         {:ok, rows} <- to_gene_rows(rows, profile.name(), layout) do
      now_rows = Enum.chunk_every(rows, 200)

      Repo.transact(fn ->
        for chunk <- now_rows,
            do:
              Repo.insert_all(Gene, chunk,
                on_conflict: {:replace_all_except, [:id]},
                conflict_target: [:species, :coord]
              )

        for b <- profile.breeds() do
          Repo.insert_all(
            Breed,
            [
              %{
                species: profile.name(),
                name: b.name,
                switch_chromosome: b.switch_chromosome,
                priority: b.priority,
                threshold: b.threshold
              }
            ],
            on_conflict: {:replace, [:switch_chromosome, :priority, :threshold]},
            conflict_target: [:species, :name]
          )
        end

        {:ok, :done}
      end)

      report
      |> Report.count(:genes, length(rows))
      |> Report.count(:breeds, length(profile.breeds()))
    else
      {:error, reason} -> Report.error(report, "gene definitions: #{inspect(reason)}")
    end
  end

  defp read_rows(dir) do
    files = dir |> Path.join("*.json") |> Path.wildcard() |> Enum.sort()

    if files == [] do
      {:error, {:no_gene_files, dir}}
    else
      {:ok, Enum.flat_map(files, &(&1 |> File.read!() |> Jason.decode!()))}
    end
  end

  @doc false
  def to_gene_rows(rows, species, %Layout{} = layout) do
    rows
    |> Enum.reduce_while({:ok, []}, fn row, {:ok, acc} ->
      with {:ok, {c, p}} <- Layout.parse_coord(row["gene"]),
           true <- c in 1..Layout.chromosome_count(layout) and p <= Layout.length_of(layout, c) do
        gene = %{
          species: species,
          coord: Layout.coord(c, p),
          position: Layout.index(layout, c, p),
          chromosome: c,
          chromosome_position: p,
          effect_dominant: blank_none(row["effectDominant"]),
          effect_recessive: blank_none(row["effectRecessive"]),
          appearance: blank_none(row["appearance"]),
          breed: blank_none(row["breed"]),
          notes: blank_none(row["notes"])
        }

        {:cont, {:ok, [gene | acc]}}
      else
        _ -> {:halt, {:error, {:bad_gene, row["gene"]}}}
      end
    end)
    |> case do
      {:ok, genes} ->
        positions = genes |> Enum.map(& &1.position) |> Enum.sort()

        if positions == Enum.to_list(0..(layout.total - 1)),
          do: {:ok, Enum.sort_by(genes, & &1.position)},
          else: {:error, {:gene_count, length(genes), layout.total}}

      error ->
        error
    end
  end

  defp blank_none(v) when v in [nil, "", "None"], do: nil
  defp blank_none(v), do: v
end

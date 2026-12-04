defmodule Gorgon.Fixtures do
  @moduledoc "Nick's real files, frozen on 2026-12-03."

  alias Gorgon.Genetics.ExportParser
  alias Gorgon.Species.Horse

  def path(rel \\ ""), do: Path.expand("../fixtures/#{rel}", __DIR__)
  def exports_dir, do: path("exports")
  def tracking_dir, do: path("tracking")
  def stats_csv, do: path("horse_stats.csv")

  @doc "%{entity => states} for every fixture export."
  def genomes do
    for file <- Path.wildcard(Path.join(exports_dir(), "Genes_*.txt")), into: %{} do
      {:ok, parsed} = file |> File.read!() |> ExportParser.parse()
      {:ok, states} = ExportParser.to_states(parsed, Horse.layout())
      {parsed.overview["Entity"], states}
    end
  end

  def sexes do
    stats_csv()
    |> File.read!()
    |> Gorgon.Importer.CSV.parse_string()
    |> Map.new(fn [name, sex | _] -> {name, sex} end)
  end
end

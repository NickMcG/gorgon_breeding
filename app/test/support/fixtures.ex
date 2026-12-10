defmodule Gorgon.Fixtures do
  @moduledoc "Nick's real files, frozen on 2026-12-03 (matings.csv on 2026-12-04)."

  alias Gorgon.Genetics.ExportParser
  alias Gorgon.Species.Horse

  def path(rel \\ ""), do: Path.expand("../fixtures/#{rel}", __DIR__)
  def exports_dir, do: path("exports")

  @doc """
  An uncaptured wild horse export (as the game writes Genes_WildHorse.txt):
  Wild Horse Cl Female's genome with chromosome 1 changed, so it matches no
  stable horse.
  """
  def wild_export do
    path("exports/Genes_WildHorseClFemale.txt")
    |> File.read!()
    |> String.replace("Entity=Wild Horse Cl Female", "Entity=Wild Horse")
    |> String.replace(~r/^01=( *)DDDD/m, "01=\\1RRRR")
  end

  def tracking_dir, do: path("tracking")
  def stats_csv, do: path("horse_stats.csv")
  def matings_csv, do: path("matings.csv")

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

  def stats_rows do
    [header | rows] =
      stats_csv() |> File.read!() |> Gorgon.Importer.CSV.parse_string(skip_headers: false)

    Enum.map(rows, &(Enum.zip(header, &1) |> Map.new()))
  end

  def breed(name), do: Enum.find_value(stats_rows(), &(&1["name"] == name && &1["breed"]))

  @doc "Observed row with integer stats (nil when blank)."
  def observation(name) do
    case Enum.find(stats_rows(), &(&1["name"] == name)) do
      nil ->
        nil

      row ->
        Map.new(row, fn {k, v} ->
          if k in ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility),
            do: {k, if(v == "", do: nil, else: String.to_integer(v))},
            else: {k, v}
        end)
    end
  end

  @doc "{foal, sire, dam, breed shown} for every foal with recorded parents."
  def foals do
    for r <- stats_rows(), r["sire"] != "", do: {r["name"], r["sire"], r["dam"], r["breed"]}
  end

  def model_params do
    fit =
      Application.app_dir(
        :gorgon,
        "priv/species/horse/model_fits/2026-11-30_stats_15_horses.json"
      )
      |> File.read!()
      |> Jason.decode!()

    Gorgon.Engine.StatModel.params(fit["params"], fit["error"])
  end
end

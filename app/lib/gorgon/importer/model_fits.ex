defmodule Gorgon.Importer.ModelFits do
  @moduledoc """
  Loads a profile's seed model fits (JSON) into `model_fits`. The newest
  `fitted_on` per kind becomes active unless another fit was activated later
  (Phase 3 refits are inserted directly and activated there).
  """

  import Ecto.Query

  alias Gorgon.Importer.Report
  alias Gorgon.Registry.ModelFit
  alias Gorgon.Repo

  def load(profile, report \\ Report.new()) do
    profile.model_fits_dir()
    |> Path.join("*.json")
    |> Path.wildcard()
    |> Enum.sort()
    |> load_files(report)
  end

  @doc "Insert fits from JSON files that are not in the database yet (by version)."
  def load_files(paths, report \\ Report.new()) do
    Enum.reduce(paths, report, fn path, report ->
      fit = path |> File.read!() |> Jason.decode!()

      attrs = %{
        species: fit["species"],
        kind: fit["kind"],
        version: fit["version"],
        fitted_on: fit["fitted_on"] && Date.from_iso8601!(fit["fitted_on"]),
        sample_size: fit["sample_size"],
        values: fit["values"],
        error: fit["error"] && fit["error"] / 1,
        params: fit["params"],
        notes: fit["notes"]
      }

      case Repo.get_by(ModelFit, species: attrs.species, kind: attrs.kind, version: attrs.version) do
        nil ->
          Repo.insert!(struct(ModelFit, attrs))
          activate_default(attrs.species, attrs.kind)
          Report.count(report, :model_fits)

        _existing ->
          report
      end
    end)
  end

  defp activate_default(species, kind) do
    scope = from f in ModelFit, where: f.species == ^species and f.kind == ^kind

    unless Repo.exists?(where(scope, [f], f.active)) do
      newest = scope |> order_by(desc: :fitted_on, desc: :id) |> limit(1) |> Repo.one!()
      Repo.update_all(where(scope, [f], f.id == ^newest.id), set: [active: true])
    end
  end
end

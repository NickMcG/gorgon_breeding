defmodule Gorgon.Learning.FitArchive do
  @moduledoc """
  Keeps every model fit outside the database too, so the database can be
  rebuilt from files: one JSON file per fit plus `active.json` (which fit of
  each kind is active), in the folder set by config `:fit_archive_dir`
  (`docs/data/model_fits`, in git). No folder configured (tests): nothing is
  written or read.

  Written after a fit is saved or activated, and after every import; loaded
  on import (fits missing from the database are inserted, then the active
  fits from `active.json` are applied). Files are only rewritten when their
  content changes.
  """

  import Ecto.Query

  alias Gorgon.Importer.{ModelFits, Report}
  alias Gorgon.Registry.ModelFit
  alias Gorgon.Repo

  def dir, do: Application.get_env(:gorgon, :fit_archive_dir)

  @doc "Write every fit and `active.json`. Returns the number of files changed."
  def write(dir \\ dir())
  def write(nil), do: 0

  def write(dir) do
    File.mkdir_p!(dir)
    fits = Repo.all(from f in ModelFit, order_by: f.id)

    changed =
      for f <- fits do
        put(Path.join(dir, file_name(f)), %{
          species: f.species,
          kind: f.kind,
          version: f.version,
          fitted_on: f.fitted_on && Date.to_iso8601(f.fitted_on),
          sample_size: f.sample_size,
          values: f.values,
          error: f.error,
          params: f.params,
          notes: f.notes
        })
      end

    active =
      fits
      |> Enum.filter(& &1.active)
      |> Enum.group_by(& &1.species)
      |> Map.new(fn {species, fs} -> {species, Map.new(fs, &{&1.kind, &1.version})} end)

    Enum.count([put(Path.join(dir, "active.json"), active) | changed], & &1)
  end

  @doc "Load archived fits into the database and apply `active.json`."
  def load(dir \\ dir(), report \\ Report.new())
  def load(nil, report), do: report

  def load(dir, report) do
    files =
      dir
      |> Path.join("*.json")
      |> Path.wildcard()
      |> Enum.reject(&(Path.basename(&1) == "active.json"))
      |> Enum.sort()

    report = ModelFits.load_files(files, report)

    case File.read(Path.join(dir, "active.json")) do
      {:ok, text} ->
        for {species, kinds} <- Jason.decode!(text), {kind, version} <- kinds do
          scope = from f in ModelFit, where: f.species == ^species and f.kind == ^kind

          if Repo.exists?(where(scope, [f], f.version == ^version)) do
            Repo.update_all(scope, set: [active: false])
            Repo.update_all(where(scope, [f], f.version == ^version), set: [active: true])
          end
        end

        report

      {:error, _} ->
        report
    end
  end

  # "<species>_<kind>_<version as a file name>.json"
  defp file_name(f) do
    slug =
      f.version
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "_")
      |> String.trim("_")

    "#{String.downcase(f.species)}_#{f.kind}_#{slug}.json"
  end

  # Write only when the content differs; true when written. Compared as decoded
  # JSON: map key order is not stable between runs (OTP 26+ orders atom keys by
  # atom index), so equal content can encode to different text.
  defp put(path, data) do
    text = Jason.encode!(data, pretty: true) <> "\n"

    with {:ok, old} <- File.read(path),
         {:ok, decoded} <- Jason.decode(old),
         true <- decoded == Jason.decode!(text) do
      false
    else
      _ ->
        File.write!(path, text)
        true
    end
  end
end

defmodule Gorgon.Importer do
  @moduledoc """
  Full import, in dependency order: gene table and breeds, seed and archived
  model fits (`Gorgon.Learning.FitArchive`),
  exports, tracking CSVs, horse stats, the mating log, the parentage check (which records
  suspected mutations), then saved predictions are compared with any newly
  arrived foals. Safe to re-run: snapshots are
  keyed by content hash and horses by name.

  Options (all paths optional; a missing one skips that step):

    * `:exports` - folder of `Genes_*.txt`
    * `:tracking` - folder with `selector_combos.csv` / `horn_combos.csv`
    * `:stats` - `horse_stats.csv`
    * `:matings` - `matings.csv` (mating attempts and shown chances)
    * `:archive_dir` - move `Genes_WildHorse.txt` here after import
    * `:wild_archive` - folder of archived wild exports, re-imported as
      candidates (skipped when the folder does not exist yet)
  """

  alias Gorgon.Learning.FitArchive

  alias Gorgon.Importer.{
    Exports,
    Genes,
    Matings,
    ModelFits,
    ParentageCheck,
    Report,
    Stats,
    Tracking
  }

  def run(opts) do
    profiles = Gorgon.Species.all()

    Report.new()
    |> then(fn r -> Enum.reduce(profiles, r, &Genes.load/2) end)
    |> then(fn r -> Enum.reduce(profiles, r, &ModelFits.load/2) end)
    |> then(&FitArchive.load(FitArchive.dir(), &1))
    |> step(opts[:exports], &Exports.import_dir(&1, [archive_dir: opts[:archive_dir]], &2))
    |> step(
      opts[:wild_archive] && File.dir?(opts[:wild_archive]) && opts[:wild_archive],
      &Exports.import_dir(&1, [candidates: true], &2)
    )
    |> step(opts[:tracking], &Tracking.import_dir(&1, Gorgon.Species.Horse, &2))
    |> step(opts[:stats], &Stats.import_file/2)
    |> step(opts[:matings], &Matings.import_file/2)
    |> ParentageCheck.run()
    |> Gorgon.Engine.validate_predictions()
    |> tap(fn _ -> FitArchive.write() end)
  end

  defp step(report, path, _fun) when path in [nil, false], do: report
  defp step(report, path, fun), do: fun.(path, report)
end

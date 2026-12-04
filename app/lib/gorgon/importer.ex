defmodule Gorgon.Importer do
  @moduledoc """
  Full import, in dependency order: gene table and breeds, seed model fits,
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
  """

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
    |> step(opts[:exports], &Exports.import_dir(&1, [archive_dir: opts[:archive_dir]], &2))
    |> step(opts[:tracking], &Tracking.import_dir(&1, Gorgon.Species.Horse, &2))
    |> step(opts[:stats], &Stats.import_file/2)
    |> step(opts[:matings], &Matings.import_file/2)
    |> ParentageCheck.run()
    |> Gorgon.Engine.validate_predictions()
  end

  defp step(report, nil, _fun), do: report
  defp step(report, path, fun), do: fun.(path, report)
end

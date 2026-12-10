defmodule Mix.Tasks.Gorgon.Import do
  @shortdoc "Import genome exports, tracking CSVs, horse stats and the mating log"
  @moduledoc """
  Imports into the registry. Safe to re-run.

      mix gorgon.import [--exports DIR] [--tracking DIR] [--stats FILE]
                        [--matings FILE] [--only exports,tracking,stats,matings]
                        [--archive-wild]

  Defaults:

    * `--exports`: the game's Reports folder (only read)
    * `--tracking`: `../docs/data` (selector_combos.csv, horn_combos.csv)
    * `--stats`: `../docs/data/horse_stats.csv`
    * `--matings`: `../docs/data/matings.csv` (recorded chances are checked
      against the mating formulas)

  `--archive-wild` moves an uncaptured wild horse export
  (`Genes_WildHorse.txt`) into the repo's gitignored `archive/wild_horses/`
  after it is imported, so the game can export the next one. Without it the
  Reports folder is never modified. Archived wild exports are always
  re-imported as candidates (gene hunting), so a rebuilt database keeps them.
  """
  use Mix.Task

  require Logger

  alias Gorgon.Importer.Report

  @switches [
    exports: :string,
    tracking: :string,
    stats: :string,
    matings: :string,
    only: :string,
    archive_wild: :boolean
  ]

  @impl true
  def run(args) do
    {opts, _, invalid} = OptionParser.parse(args, strict: @switches)
    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")

    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    only = opts[:only] && opts[:only] |> String.split(",") |> Enum.map(&String.trim/1)
    want = fn step -> is_nil(only) or step in only end
    docs = Path.expand("../docs/data", File.cwd!())

    import_opts = [
      exports:
        want.("exports") && (opts[:exports] || Application.fetch_env!(:gorgon, :reports_dir)),
      tracking: want.("tracking") && (opts[:tracking] || docs),
      stats: want.("stats") && (opts[:stats] || Path.join(docs, "horse_stats.csv")),
      matings: want.("matings") && (opts[:matings] || Path.join(docs, "matings.csv")),
      archive_dir: opts[:archive_wild] && Application.fetch_env!(:gorgon, :wild_archive_dir),
      wild_archive: want.("exports") && Application.fetch_env!(:gorgon, :wild_archive_dir)
    ]

    import_opts = Enum.map(import_opts, fn {k, v} -> {k, v || nil} end)
    for {k, v} <- import_opts, v, do: Mix.shell().info("#{k}: #{v}")

    report = Gorgon.Importer.run(import_opts)
    print(report)
    for notice <- Gorgon.Learning.pending_notices(), do: Mix.shell().info("[notice] " <> notice)
    if Report.messages(report, :error) != [], do: exit({:shutdown, 1})
  end

  defp print(report) do
    for {level, msg} <- Report.messages(report) do
      Mix.shell().info("[#{level}] #{msg}")
    end

    counts = report.counts |> Enum.sort() |> Enum.map_join(", ", fn {k, v} -> "#{k}=#{v}" end)
    Mix.shell().info("done: " <> counts)
  end
end

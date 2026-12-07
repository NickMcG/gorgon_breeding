defmodule Mix.Tasks.Gorgon.Screenshots do
  @shortdoc "Import stable-preview screenshots (size, stats, crops)"
  @moduledoc """
      mix gorgon.screenshots [--dir DIR] [--keep] [--dry-run] [--recheck-flagged]
                             [--view FILE ...]

  Scans new screenshots in the game's Screenshots folder. Stable previews are
  matched to horses by name; the horse's width and height are measured
  relative to this session's shot of the reference horse (197), stats and
  breed are checked against the registry (missing stats are filled in), and
  a crop + silhouette mask are saved to `docs/data/horse_images/<date>/`
  with a row in `docs/data/horse_images/screenshots.csv`.

  A preview with no low-confidence flags is then moved to the macOS Trash
  (recoverable). Flagged previews and other screenshots are never moved.

    * `--keep`: move nothing to the Trash
    * `--dry-run`: scan and report only; record and save nothing
    * `--recheck-flagged`: scan previously flagged previews again (e.g.
      after adding a reference shot to that session)
    * `--view FILE`: this shot is an extra view (camera rotated or zoomed,
      for coat, markings or headgear). It gets a full-size crop and the
      name/stat checks, but no size. Repeat for several; the `Gorgon-`
      prefix and `.png` may be left off (`--view 2026-12-07-03-52-54Z`).
  """
  use Mix.Task

  require Logger

  alias Gorgon.Importer.{Report, Screenshots}

  @impl true
  def run(args) do
    {opts, _, invalid} =
      OptionParser.parse(args,
        strict: [
          dir: :string,
          keep: :boolean,
          dry_run: :boolean,
          recheck_flagged: :boolean,
          view: :keep
        ]
      )

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    views = for {:view, v} <- opts, do: file_name(v)
    report = Screenshots.import_dir(Keyword.put(Keyword.delete(opts, :view), :views, views))

    for {level, msg} <- Report.messages(report), do: Mix.shell().info("[#{level}] #{msg}")
    counts = report.counts |> Enum.sort() |> Enum.map_join(", ", fn {k, v} -> "#{k}=#{v}" end)
    Mix.shell().info("done: " <> counts)
    if opts[:dry_run], do: Mix.shell().info("Dry run: nothing recorded, saved or moved.")
    if Report.messages(report, :error) != [], do: exit({:shutdown, 1})
  end

  defp file_name(v) do
    v = Path.basename(v)
    v = if String.starts_with?(v, "Gorgon-"), do: v, else: "Gorgon-" <> v
    if String.ends_with?(v, ".png"), do: v, else: v <> ".png"
  end
end

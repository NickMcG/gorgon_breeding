defmodule Gorgon.Overlay.WildTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer}
  alias Gorgon.Importer.Exports
  alias Gorgon.Overlay.Wild

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    File.cp!(Fixtures.stats_csv(), Path.join(dir, "horse_stats.csv"))

    File.write!(
      Path.join(dir, "matings.csv"),
      "date,sire,dam,result,success_chance,male_chance,foal,notes,started_at\n"
    )

    previous = Application.get_env(:gorgon, :data_dir)
    Application.put_env(:gorgon, :data_dir, dir)
    on_exit(fn -> Application.put_env(:gorgon, :data_dir, previous) end)

    Importer.run(
      exports: Fixtures.exports_dir(),
      stats: Path.join(dir, "horse_stats.csv"),
      matings: Path.join(dir, "matings.csv")
    )

    reports = Path.join(dir, "Reports")
    File.mkdir_p!(reports)
    path = Path.join(reports, "Genes_WildHorse.txt")
    File.write!(path, Fixtures.wild_export())

    %{dir: dir, path: path, archive: Path.join(dir, "archive")}
  end

  test "a wild export becomes an open candidate, archived; edits go to wild_horses.csv", c do
    report = Exports.import_file(c.path, archive_dir: c.archive)
    assert report.counts[:candidates_created] == 1
    refute File.exists?(c.path)
    assert [archived] = File.ls!(c.archive)
    assert archived =~ ~r/^Genes_WildHorse_\d{8}T\d{6}Z\.txt$/

    assert [e] = Wild.list()
    assert e.decision == "open" and e.status == "candidate" and e.sex == nil
    assert Wild.open_count() == 1

    {:ok, e} = Wild.update(e.id, %{"sex" => "female", "horns" => "deer antlers"})
    assert e.sex == "female" and e.horns == "deer antlers"

    csv = File.read!(Wild.path())
    assert csv =~ "candidate,seen_at,sex,breed,horns,decision,captured_as,notes"
    assert csv =~ "#{e.id},"
    assert csv =~ ",female,,deer antlers,open,"

    assert {:error, _} = Wild.update(e.id, %{"sex" => "mare"})

    {:ok, e} = Wild.update(e.id, %{"decision" => "passed"})
    assert e.decision == "passed"
    assert Wild.open_count() == 0
    # Still one row: the update replaced it.
    assert length(String.split(String.trim(File.read!(Wild.path())), "\n")) == 2

    # A rebuilt database gets it back from the archive (and does not duplicate it).
    r = Importer.run(wild_archive: c.archive)
    assert r.counts[:skipped_duplicates] == 1
    assert [_] = Wild.list()
  end

  test "the hunt judges a candidate from its genome", c do
    Exports.import_file(c.path, archive_dir: c.archive)
    [e] = Wild.list()

    assert {:ok, r} = Engine.hunt(e.states)
    assert r.verdict in [:capture, :maybe, :skip]
    assert Map.keys(r.by_sex) == ["female", "male"]
    assert is_binary(elem(r.breed_guess, 0))
    assert map_size(r.stats) == 7

    {:ok, r} = Engine.hunt(e.states, sex: "female", breed: "Calico")
    assert Map.keys(r.by_sex) == ["female"]
    assert r.breed == "Calico"
  end
end

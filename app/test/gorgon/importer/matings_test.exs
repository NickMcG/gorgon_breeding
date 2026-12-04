defmodule Gorgon.Importer.MatingsTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Fixtures, Importer, Repo}
  alias Gorgon.Importer.{Matings, Report}
  alias Gorgon.Registry.Mating

  @moduletag :tmp_dir

  test "imports the log, checks shown chances, and is idempotent" do
    report =
      Importer.run(
        exports: Fixtures.exports_dir(),
        stats: Fixtures.stats_csv(),
        matings: Fixtures.matings_csv()
      )

    assert report.counts[:matings] == 24
    # 223's stats were not recorded in the 2026-12-03 fixture, so only the
    # six readings with sire 188 can be checked.
    assert report.counts[:mating_chances_checked] == 6
    assert Report.messages(report, :warn) == []

    Matings.import_file(Fixtures.matings_csv())
    assert Repo.aggregate(Mating, :count) == 24

    foal = Repo.get_by!(Gorgon.Registry.Horse, name: "Baby Horse 225")
    assert Repo.get_by!(Mating, foal_id: foal.id).result == "foal"
  end

  test "a chance that disagrees with the formula is flagged", %{tmp_dir: dir} do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    csv = Path.join(dir, "matings.csv")

    File.write!(csv, """
    date,sire,dam,result,success_chance,male_chance,foal,notes
    2026-12-04,Baby Horse 188,Wild Horse Female 02B1,checked,62.25,58.50,,
    """)

    report = Matings.import_file(csv)
    assert [{:warn, warning}] = Report.messages(report, :warn)
    assert warning =~ "success 62.25 (formula 65.25)"
  end

  test "unknown horses and results are errors", %{tmp_dir: dir} do
    csv = Path.join(dir, "matings.csv")

    File.write!(csv, """
    date,sire,dam,result,success_chance,male_chance,foal,notes
    2026-12-04,Nobody,,checked,,,,
    2026-12-04,,,maybe,,,,
    """)

    report = Matings.import_file(csv)
    assert length(Report.messages(report, :error)) == 2
  end
end

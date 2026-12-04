defmodule Gorgon.Importer.StatsHornsTest do
  use Gorgon.DataCase, async: false

  import Ecto.Query

  alias Gorgon.{Fixtures, Importer, Repo}
  alias Gorgon.Importer.{Report, Stats}
  alias Gorgon.Registry.TraitTrial

  @moduletag :tmp_dir

  test "the horns column records headgear, horn and antler trials", %{tmp_dir: dir} do
    Importer.run(exports: Fixtures.exports_dir())
    csv = Path.join(dir, "horse_stats.csv")

    File.write!(csv, """
    name,sex,breed,horns
    Baby Horse 226,male,Standardbred,none
    Baby Horse 225,male,Plateau Pony,moose antlers
    Baby Horse 224,male,Plateau Pony,wings
    """)

    report = Stats.import_file(csv)
    assert [{:error, msg}] = Report.messages(report, :error)
    assert msg =~ "wings"

    trials =
      Repo.all(
        from t in TraitTrial, join: h in assoc(t, :horse), select: {h.name, t.trait, t.present}
      )

    assert {"Baby Horse 226", "horn", false} in trials
    assert {"Baby Horse 226", "antler", false} in trials
    assert {"Baby Horse 225", "antler", true} in trials
    assert {"Baby Horse 225", "horn", false} in trials
    assert {"Baby Horse 225", "headgear", true} in trials
    assert {"Baby Horse 226", "headgear", false} in trials

    # Re-import is idempotent; a corrected value updates the trial.
    File.write!(csv, "name,horns\nBaby Horse 225,none\n")
    report = Stats.import_file(csv)
    # headgear and antler both flip back to absent.
    assert report.counts[:trait_trials_changed] == 2
  end
end

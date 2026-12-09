defmodule Gorgon.Learning.FitArchiveTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.Importer.ModelFits
  alias Gorgon.Learning
  alias Gorgon.Learning.FitArchive
  alias Gorgon.Registry.ModelFit

  @moduletag :tmp_dir

  test "fits and the active choice survive a database rebuild", %{tmp_dir: dir} do
    ModelFits.load(Gorgon.Species.Horse)
    [seed] = Repo.all(ModelFit)

    {:ok, second} =
      Repo.insert(%ModelFit{
        species: "Horse",
        kind: "stats",
        version: "2026-12-08 test refit",
        fitted_on: ~D[2026-12-08],
        params: Map.put(seed.params, "note", "changed"),
        error: 3.9
      })

    {:ok, _} = Learning.activate(second.id)
    assert FitArchive.write(dir) == 3
    # Unchanged content: nothing rewritten.
    assert FitArchive.write(dir) == 0

    # Rebuild: empty table, seed fits first (the seed becomes active), then the archive.
    Repo.delete_all(ModelFit)
    ModelFits.load(Gorgon.Species.Horse)
    FitArchive.load(dir)

    fits = Repo.all(ModelFit)
    assert length(fits) == 2
    active = Enum.find(fits, & &1.active)
    assert active.version == "2026-12-08 test refit"
    assert active.params == second.params
    assert active.fitted_on == ~D[2026-12-08]
  end

  test "no folder configured: nothing written or read" do
    assert FitArchive.write(nil) == 0
    assert FitArchive.load(nil, :report) == :report
  end
end

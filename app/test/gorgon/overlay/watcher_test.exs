defmodule Gorgon.Overlay.WatcherTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.Fixtures
  alias Gorgon.Overlay.Watcher
  alias Gorgon.Registry

  @moduletag :tmp_dir

  defp eventually(fun, tries \\ 60) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(250) && eventually(fun, tries - 1)
    end
  end

  test "imports exports present at start, then new ones as they arrive", %{tmp_dir: dir} do
    Gorgon.Species.all()
    |> Enum.each(&Gorgon.Importer.Genes.load(&1, Gorgon.Importer.Report.new()))

    reports = Path.join(dir, "Reports")
    File.mkdir_p!(reports)

    File.cp!(
      Path.join(Fixtures.exports_dir(), "Genes_BabyHorse226.txt"),
      Path.join(reports, "Genes_BabyHorse226.txt")
    )

    start_supervised!({Watcher, reports_dir: reports, screenshots_dir: Path.join(dir, "none")})

    assert eventually(fn -> Registry.get_horse_by_name("Baby Horse 226") end)
    assert Enum.any?(Watcher.log(), &(&1.msg =~ "horses_created 1"))

    File.cp!(
      Path.join(Fixtures.exports_dir(), "Genes_BabyHorse197.txt"),
      Path.join(reports, "Genes_BabyHorse197.txt")
    )

    assert eventually(fn -> Registry.get_horse_by_name("Baby Horse 197") end)
    # The game's file is only read.
    assert File.exists?(Path.join(reports, "Genes_BabyHorse197.txt"))
  end
end

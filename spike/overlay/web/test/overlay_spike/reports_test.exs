defmodule OverlaySpike.ReportsTest do
  use ExUnit.Case, async: true

  import OverlaySpike.ReportsFixtures
  alias OverlaySpike.Reports

  @moduletag :tmp_dir

  test "lists regular files newest first, skipping dotfiles and dirs", %{tmp_dir: dir} do
    write_files(dir, [
      {"Genes_Old.txt", genome("Old"), 1_000},
      {"Genes_New.txt", genome("New"), 3_000},
      {"notes.txt", "x", 2_000},
      {".DS_Store", "x", 4_000}
    ])

    File.mkdir_p!(Path.join(dir, "archive"))

    assert {:ok, files} = Reports.list(dir)
    assert Enum.map(files, & &1.name) == ["Genes_New.txt", "notes.txt", "Genes_Old.txt"]
  end

  test "newest_entity reads the newest genome, ignoring non-genome files", %{tmp_dir: dir} do
    write_files(dir, [
      {"Genes_A.txt", genome("Baby Horse 197"), 1_000},
      {"Genes_B.txt", genome("Wild Horse"), 2_000},
      {"other.txt", "[Overview]\nEntity=Nope\n", 3_000}
    ])

    {:ok, files} = Reports.list(dir)
    assert Reports.newest_entity(files) == "Wild Horse"
  end

  test "newest_entity is nil without genome files", %{tmp_dir: dir} do
    write_files(dir, [{"other.txt", "hi", 1_000}])
    {:ok, files} = Reports.list(dir)
    assert Reports.newest_entity(files) == nil
  end

  test "missing folder is an error, not a crash" do
    assert {:error, :enoent} = Reports.list("/nonexistent/reports")
  end

  test "overview_value only reads the [Overview] section and handles CRLF" do
    text = "[Overview]\r\nEntity=Baby Horse 220\r\n[Genes]\r\nEntity=wrong\r\n"
    assert Reports.overview_value(text, "Entity") == "Baby Horse 220"
    assert Reports.overview_value("[Genes]\nEntity=x\n", "Entity") == nil
  end

  test "list does not modify the folder", %{tmp_dir: dir} do
    write_files(dir, [{"Genes_WildHorse.txt", genome("Wild"), 1_000}])
    before = File.ls!(dir)
    {:ok, files} = Reports.list(dir)
    Reports.newest_entity(files)
    assert File.ls!(dir) == before
  end
end

defmodule Gorgon.Importer.ExportsTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Fixtures, Registry}
  alias Gorgon.Importer.{Exports, Report}

  @moduletag :tmp_dir

  defp export_text(name), do: File.read!(Path.join(Fixtures.exports_dir(), name))

  defp write(dir, name, text) do
    path = Path.join(dir, name)
    File.write!(path, text)
    path
  end

  defp rename_entity(text, from, to), do: String.replace(text, "Entity=#{from}", "Entity=#{to}")

  test "an export that contradicts a known position is refused", %{tmp_dir: dir} do
    text = export_text("Genes_BabyHorse197.txt")
    Exports.import_file(write(dir, "a.txt", text))

    bad = String.replace(text, "01=       DDRR", "01=       RDRR")
    report = Exports.import_file(write(dir, "b.txt", bad))
    assert [{:error, msg}] = Report.messages(report)
    assert msg =~ "disagrees with recorded genome at 1 known positions"
  end

  test "an identical genome under a new name is reported as a possible rename", %{tmp_dir: dir} do
    text = export_text("Genes_BabyHorse197.txt")
    Exports.import_file(write(dir, "a.txt", text))

    report =
      Exports.import_file(write(dir, "b.txt", rename_entity(text, "Baby Horse 197", "Thunder")))

    assert [{:warn, msg}] = Report.messages(report)
    assert msg =~ ~s|mix gorgon.rename "Baby Horse 197" "Thunder"|
    assert Registry.get_horse_by_name("Thunder") == nil
  end

  test "rename_horse renames and keeps height references", %{tmp_dir: dir} do
    Exports.import_file(write(dir, "a.txt", export_text("Genes_BabyHorse197.txt")))
    h = Registry.get_horse_by_name!("Baby Horse 197")

    Registry.upsert_observation(h.id, %{
      height_relation: "reference",
      height_reference: "Baby Horse 197"
    })

    assert {:ok, _} = Registry.rename_horse("Baby Horse 197", "Thunder")
    assert Registry.get_observation(h.id).height_reference == "Thunder"
    assert {:error, :not_found} = Registry.rename_horse("Nobody", "X")
  end

  describe "wild candidates (Genes_WildHorse.txt)" do
    setup %{tmp_dir: dir} do
      reports = Path.join(dir, "Reports")
      File.mkdir_p!(reports)

      text =
        rename_entity(
          export_text("Genes_WildHorseBlMale.txt"),
          "Wild Horse Bl Male",
          "Wild Horse"
        )

      {:ok, reports: reports, archive: Path.join(dir, "archive"), text: text}
    end

    test "without archiving, the file stays and a candidate is stored", %{
      reports: reports,
      text: text
    } do
      path = write(reports, "Genes_WildHorse.txt", text)
      report = Exports.import_dir(reports)
      assert report.counts.candidates_created == 1
      assert File.exists?(path)
      assert [%{status: "candidate", origin: "wild"}] = Registry.list_horses(status: "candidate")
    end

    test "with archiving, the file is moved (not deleted) and re-export is possible", %{
      reports: reports,
      archive: archive,
      text: text
    } do
      write(reports, "Genes_WildHorse.txt", text)
      report = Exports.import_dir(reports, archive_dir: archive)
      assert report.counts.archived == 1
      refute File.exists?(Path.join(reports, "Genes_WildHorse.txt"))
      assert [archived] = File.ls!(archive)
      assert File.read!(Path.join(archive, archived)) == text
    end

    test "a later named export with the same genome links the candidate", %{
      reports: reports,
      text: text
    } do
      write(reports, "Genes_WildHorse.txt", text)
      Exports.import_dir(reports)

      named = rename_entity(text, "Wild Horse", "Stormy")
      report = Exports.import_file(write(reports, "Genes_Stormy.txt", named))
      assert [{:info, msg}] = Report.messages(report)
      assert msg =~ "linked as captured"

      horse = Registry.get_horse_by_name!("Stormy")
      assert horse.status == "active" and horse.origin == "wild"
      assert length(Registry.list_genomes(horse.id)) == 2
      assert Registry.list_horses(status: "candidate") == []
    end
  end
end

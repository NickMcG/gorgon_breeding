defmodule Gorgon.ImporterTest do
  use Gorgon.DataCase, async: false

  import Ecto.Query

  alias Gorgon.{Fixtures, Importer, Registry, Repo}
  alias Gorgon.Importer.Report
  alias Gorgon.Registry.{Breed, Gene, Genome, Horse, TraitTrial}

  defp full_import do
    Importer.run(
      exports: Fixtures.exports_dir(),
      tracking: Fixtures.tracking_dir(),
      stats: Fixtures.stats_csv()
    )
  end

  setup do
    {:ok, report: full_import()}
  end

  test "Nick's sample files load without errors or hand edits", %{report: report} do
    assert Report.messages(report, :error) == []
    assert Report.messages(report, :warn) == []
    assert report.counts.genomes_added == 19
    assert report.counts.stat_rows == 19
  end

  test "gene table: 1,576 genes from the JSON, coordinates match the layout" do
    assert Repo.aggregate(Gene, :count) == 1576
    gene = Repo.get_by!(Gene, coord: "08B2")
    assert gene.chromosome == 8 and gene.chromosome_position == 6
    assert gene.appearance == "Horn"

    selectors =
      Repo.all(
        from g in Gene, where: g.appearance == "Selector", select: g.chromosome, distinct: true
      )

    assert Enum.sort(selectors) == [9, 13, 17, 21, 25, 29, 33, 37, 41, 45]
    assert Repo.aggregate(Breed, :count) == 10
  end

  # Design finding: the old CSV snapshots and the full exports differ at 0
  # positions. Any difference would have been reported as a conflict.
  test "tracking CSV snapshots agree with the full exports", %{report: report} do
    assert report.counts.csv_snapshots_added == 36 + 59
    refute Enum.any?(Report.messages(report), fn {_, m} -> m =~ "disagrees" end)

    h197 = Registry.get_horse_by_name!("Baby Horse 197")
    export = Repo.one!(from g in Genome, where: g.horse_id == ^h197.id and g.source == "export")
    assert Registry.current_states(h197.id) == export.states
  end

  test "horses only in the tracking CSVs become released records with partial genomes" do
    h187 = Registry.get_horse_by_name!("Baby Horse 187")
    assert h187.status == "released"
    assert Registry.current_states(h187.id) |> Gorgon.Genetics.Genome.unknown_count() > 0

    assert Registry.get_horse_by_name!("Baby Horse 212")
           |> then(&Registry.get_observation(&1.id).breed_shown) == "Standardbred"

    # "???" in the notes column is not a breed
    assert Registry.get_observation(h187.id) == nil
  end

  test "horn CSV: 59 failure trials" do
    assert Repo.aggregate(
             from(t in TraitTrial, where: t.trait == "horn" and t.present == false),
             :count
           ) == 59
  end

  test "horse stats: sex, status, parents and observations" do
    h197 = Registry.get_horse_by_name!("Baby Horse 197")
    assert h197.sex == "male" and h197.status == "active"
    obs = Registry.get_observation(h197.id)
    assert obs.breed_shown == "Standardbred"
    assert {obs.temperament, obs.friendliness, obs.virility} == {75, 100, 85}
    assert obs.height_relation == "reference" and obs.height_reference == "Baby Horse 197"

    h210 = Registry.get_horse_by_name!("Baby Horse 210")
    assert h210.status == "released" and h210.released_on == ~D[2026-12-03]

    h199 = Registry.get_horse_by_name!("Baby Horse 199")
    assert Registry.get_observation(h199.id).friendliness == nil

    h221 = Repo.preload(Registry.get_horse_by_name!("Baby Horse 221"), [:sire, :dam])
    assert {h221.sire.name, h221.dam.name} == {"Baby Horse 188", "Wild Horse St Female"}
    assert h221.parentage_source == "record" and h221.origin == "bred"
  end

  test "recorded parents all have zero conflicts; no other pair is suggested", %{report: report} do
    checked = report.data.parents_checked
    assert length(checked) == 6
    assert Enum.all?(checked, &(&1.conflicts == 0))
    assert report.data.parent_suggestions == []
  end

  test "re-running adds nothing" do
    horses = Repo.aggregate(Horse, :count)
    genomes = Repo.aggregate(Genome, :count)
    report = full_import()
    assert Report.messages(report, :error) == []
    assert Repo.aggregate(Horse, :count) == horses
    assert Repo.aggregate(Genome, :count) == genomes
    refute Map.has_key?(report.counts, :genomes_added)
  end
end

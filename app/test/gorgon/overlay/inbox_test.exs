defmodule Gorgon.Overlay.InboxTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Fixtures, Importer}
  alias Gorgon.Overlay.Inbox
  alias Gorgon.Registry.Screenshot
  alias Gorgon.Repo

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    File.cp!(Fixtures.stats_csv(), Path.join(dir, "horse_stats.csv"))

    File.write!(Path.join(dir, "matings.csv"), """
    date,sire,dam,result,success_chance,male_chance,foal,notes,started_at
    2026-12-07,Baby Horse 197,Baby Horse 199,pregnant,,,,,2026-12-07 09:00
    """)

    previous = Application.get_env(:gorgon, :data_dir)
    Application.put_env(:gorgon, :data_dir, dir)
    on_exit(fn -> Application.put_env(:gorgon, :data_dir, previous) end)

    Importer.run(
      exports: Fixtures.exports_dir(),
      stats: Path.join(dir, "horse_stats.csv"),
      matings: Path.join(dir, "matings.csv")
    )

    %{dir: dir}
  end

  @stats %{
    "temperament" => 70,
    "toughness" => 45,
    "ruggedness" => 80,
    "enthusiasm" => 90,
    "friendliness" => 100,
    "intelligence" => 40,
    "virility" => 80
  }

  defp shot(attrs) do
    horse = attrs[:horse] && Gorgon.Registry.get_horse_by_name(attrs[:horse])

    text =
      Map.merge(
        %{
          "name" => attrs[:horse] || "Baby Horse 229",
          "breed" => "Standardbred",
          "sex" => "male",
          "father" => "Baby Horse 197",
          "mother" => "Baby Horse 199",
          "stats" => @stats,
          "capped" => ["friendliness"],
          "missing" => []
        },
        attrs[:text] || %{}
      )

    Repo.insert!(%Screenshot{
      file_name: "Gorgon-2026-12-09-15-00-#{System.unique_integer([:positive])}Z.png",
      taken_at: ~U[2026-12-09 15:00:00Z],
      kind: attrs[:kind] || "preview",
      horse_id: horse && horse.id,
      background: "beige",
      relative_width: attrs[:relative_width] || 0.9,
      reference_width: attrs[:reference_width],
      text: text,
      flags: attrs[:flags] || [],
      notes: [],
      review: "pending"
    })
  end

  test "a new foal: drafted from the screen, Keep adds its row and marks the mating", %{dir: dir} do
    s = shot(%{})
    assert [%{id: id}] = Inbox.pending()
    assert id == s.id

    d = Inbox.draft(Inbox.get(s.id))
    assert d["new?"]
    assert d["name"] == "Baby Horse 229"

    assert {d["sex"], d["sire"], d["dam"], d["friendliness"]} ==
             {"male", "Baby Horse 197", "Baby Horse 199", "100"}

    assert d["height_vs_197"] =~ ~r/^shorter \(0\.90 x 197, head-on width, beige, 2026-12-\d\d\)$/
    assert d["notes"] =~ "stats read from screenshot 2026-12-"
    assert d["notes"] =~ "friendliness shown as 100+ (capped)"

    assert {:ok, r} = Inbox.keep(s.id, Map.put(d, "coat", "bay"))
    assert r.new? and r.foal_of == {"Baby Horse 197", "Baby Horse 199"}
    # Trash is off in tests.
    refute r.trashed?

    stats_csv = File.read!(Path.join(dir, "horse_stats.csv"))

    assert stats_csv =~
             "Baby Horse 229,male,Standardbred,Baby Horse 197,Baby Horse 199,70,45,80,90,100,40,80,active,"

    assert stats_csv =~ ",bay,"

    assert File.read!(Path.join(dir, "matings.csv")) =~
             "2026-12-07,Baby Horse 197,Baby Horse 199,foal,,,Baby Horse 229,,2026-12-07 09:00"

    assert Inbox.pending() == []
    assert Repo.get!(Screenshot, s.id).review == "kept"
    h = Gorgon.Registry.get_horse_by_name("Baby Horse 229")
    assert Repo.get!(Screenshot, s.id).horse_id == h.id
  end

  test "a known horse: the record wins over a misread; Keep changes only edited fields", %{
    dir: dir
  } do
    before = File.read!(Path.join(dir, "horse_stats.csv"))
    # 197's preview shows no parents (wild-born line).
    no_parents = %{"father" => nil, "mother" => nil}

    s =
      shot(%{
        horse: "Baby Horse 197",
        text: Map.put(no_parents, "stats", Map.put(@stats, "temperament", 76))
      })

    d = Inbox.draft(Inbox.get(s.id))

    refute d["new?"]
    # Recorded 75; the screen read 76.
    assert d["temperament"] == "75"
    assert Inbox.read_values(Inbox.get(s.id))["temperament"] == "76"

    assert {:ok, %{new?: false, unchanged?: true}} = Inbox.keep(s.id, d)
    assert File.read!(Path.join(dir, "horse_stats.csv")) == before

    s2 = shot(%{horse: "Baby Horse 197", text: no_parents})
    d2 = Inbox.draft(Inbox.get(s2.id))

    assert {:ok, %{unchanged?: false, foal_of: nil}} =
             Inbox.keep(s2.id, Map.put(d2, "mane", "black"))

    after_csv = File.read!(Path.join(dir, "horse_stats.csv"))
    assert after_csv =~ ~r/Baby Horse 197,male,Standardbred,,,75,[^\n]*,black,/
    # Only that row changed.
    assert length(String.split(after_csv, "\n")) == length(String.split(before, "\n"))
  end

  test "bad values are refused and nothing is written", %{dir: dir} do
    before = File.read!(Path.join(dir, "horse_stats.csv"))
    s = shot(%{})
    d = Inbox.draft(Inbox.get(s.id))

    assert {:error, "not a stat value" <> _} = Inbox.keep(s.id, Map.put(d, "toughness", "120"))

    assert {:error, "unknown parent: Baby Horse 999"} =
             Inbox.keep(s.id, Map.put(d, "dam", "Baby Horse 999"))

    assert {:error, "sex must be" <> _} = Inbox.keep(s.id, Map.put(d, "sex", ""))

    assert File.read!(Path.join(dir, "horse_stats.csv")) == before
    assert [_] = Inbox.pending()
  end

  test "Dismiss writes nothing", %{dir: dir} do
    before = File.read!(Path.join(dir, "horse_stats.csv"))
    s = shot(%{})
    assert :ok = Inbox.dismiss(s.id)
    assert Inbox.pending() == []
    assert Repo.get!(Screenshot, s.id).review == "dismissed"
    assert File.read!(Path.join(dir, "horse_stats.csv")) == before
    assert {:error, _} = Inbox.keep(s.id, %{})
  end

  test "no height from a flagged outline or an extra view" do
    assert Inbox.height(shot(%{flags: ["faint_outline"]})) == nil
    assert Inbox.height(shot(%{kind: "view", relative_width: nil})) == nil
    assert Inbox.height(shot(%{relative_width: 1.004})) =~ "same height (1.00 x 197"
    assert Inbox.height(shot(%{relative_width: 1.05})) =~ "taller (1.05 x 197"
    assert Inbox.height(shot(%{flags: ["no_reference_shot"]})) == nil

    # After a camera change the size is against this session's 197 shot.
    assert Inbox.height(
             shot(%{flags: ["camera_changed"], relative_width: 0.874, reference_width: 159.0})
           ) =~
             ~r/^shorter \(0\.87 x 197, head-on width, beige, 2026-12-\d\d, against this session's 197 shot: camera changed, 197 = 159 px\)$/
  end

  test "horses with genes but no stats" do
    missing = Inbox.missing_stats()
    # Both have genomes and a row with every stat blank in the fixture.
    assert "Baby Horse 199" in missing
    assert "Baby Horse 223" in missing
    refute "Baby Horse 197" in missing
  end

  test "the model's prediction for the breed read" do
    p = Inbox.prediction("Baby Horse 197", "Standardbred")
    assert is_number(p["temperament"])
    assert Inbox.prediction("Baby Horse 197", "Not A Breed") == nil
    assert Inbox.prediction("Baby Horse 229", "Standardbred") == nil
  end
end

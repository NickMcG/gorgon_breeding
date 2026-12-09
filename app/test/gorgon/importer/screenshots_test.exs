defmodule Gorgon.Importer.ScreenshotsTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Fixtures, Importer, Repo}
  alias Gorgon.Importer.{PreviewText, Report, Screenshots}
  alias Gorgon.Registry.Screenshot

  defp scan(time) do
    json =
      Fixtures.path("screenshots/Gorgon-2026-12-04-#{time}Z.json")
      |> File.read!()
      |> Jason.decode!()

    name = "Gorgon-2026-12-04-#{time}Z.png"
    {name, json}
  end

  defp built(time, text_fun \\ & &1) do
    {name, json} = scan(time)
    text = json["infoText"] |> PreviewText.parse() |> text_fun.()
    Screenshots.build(name, Screenshots.taken_at(name), json, text)
  end

  defp ref(taken_at, width), do: %{taken_at: taken_at, width: width, height: 323}

  describe "reading the preview text" do
    test "name, breed and all seven stats; 100+ is a capped 100" do
      {_, json} = scan("17-43-30")
      t = PreviewText.parse(json["infoText"])
      assert t.name == "Baby Horse 197"
      assert t.breed == "Standardbred"

      assert t.stats == %{
               "temperament" => 75,
               "toughness" => 49,
               "ruggedness" => 82,
               "enthusiasm" => 94,
               "friendliness" => 100,
               "intelligence" => 51,
               "virility" => 85
             }

      assert t.capped == ["friendliness"]
      assert t.missing == []
      assert t.sex == "male"
    end

    test "a Fertility label means a mare" do
      {_, json} = scan("17-43-52")
      assert PreviewText.parse(json["infoText"]).sex == "female"
    end

    test "parents, and Fertility read as virility" do
      {_, json} = scan("17-43-58")
      t = PreviewText.parse(json["infoText"])
      assert t.father == "Baby Horse 188"
      assert t.mother == "Baby Horse 220"
      assert t.stats["virility"] == 31
    end

    test "a value Vision skipped is re-read from the label + value box" do
      {_, json} = scan("17-43-52")
      t = PreviewText.parse(json["infoText"])
      assert t.missing == ["toughness"]
      assert {x, _y, 320, _h} = t.retry["toughness"]
      assert x < 1630

      filled = PreviewText.fill(t, %{"toughness" => ["Toughness", "8"]})
      assert filled.stats["toughness"] == 8
      assert filled.missing == []
      assert filled.retry == %{}

      # An unreadable second read changes nothing.
      assert PreviewText.fill(t, %{"toughness" => ["Toughness"]}).missing == ["toughness"]
    end

    test "stat cells" do
      assert PreviewText.stat_value("100+") == {:ok, 100, true}
      assert PreviewText.stat_value("O") == {:ok, 0, false}
      assert PreviewText.stat_value(" 43 ") == {:ok, 43, false}
      assert PreviewText.stat_value("101") == :error
      assert PreviewText.stat_value("Sanguijela") == :error
      assert PreviewText.stat_value(nil) == :error
    end
  end

  test "file names give the UTC time; other files are ignored" do
    assert Screenshots.taken_at("Gorgon-2026-12-04-17-43-30Z.png") == ~U[2026-12-04 17:43:30Z]
    assert Screenshots.taken_at("Gorgon-2026-12-04-17-43-30Z.jpg") == nil
    assert Screenshots.taken_at("notes.txt") == nil
  end

  describe "with the fixture stable" do
    setup do
      Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
      :ok
    end

    test "OCR's I for l still finds the horse" do
      assert Screenshots.find_horse("Wild Horse CI Female").name == "Wild Horse Cl Female"
      assert Screenshots.find_horse("Wild Horse Bl Male").name == "Wild Horse Bl Male"
      assert Screenshots.find_horse("Baby Horse 1267") == nil
    end

    test "a clean shot of a known horse has no flags and a size relative to the reference" do
      s = built("17-50-59") |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])
      assert s.kind == "preview"
      assert s.horse.name == "Baby Horse 188"
      assert s.background == "black"
      assert s.flags == []
      assert s.relative_width == Float.round(114 / 167, 4)
    end

    test "a dark, tall horse: the whole panel is found" do
      # Intelligence 0 needs the second OCR read (as in the importer).
      s =
        built("21-22-06", &PreviewText.fill(&1, %{"intelligence" => ["Intelligence 0"]}))
        |> Screenshots.judge([ref(~U[2026-12-04 21:21:55Z], 165)])

      assert s.panel == %{"x" => 1710, "y" => 298, "w" => 751, "h" => 462}
      assert s.horse.name == "Wild Horse St Female"
      assert s.width == 169
      assert s.flags == []
    end

    test "a pale pony on beige is flagged faint and broken" do
      s = built("17-43-34") |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])
      assert "faint_outline" in s.flags
      assert "broken_outline" in s.flags
    end

    test "session reference: missing, or the camera moved" do
      s = built("17-50-59") |> Screenshots.judge([ref(~U[2026-12-04 12:00:00Z], 167)])
      assert s.flags == ["no_reference_shot"]
      assert s.reference_width == 167.0

      s = built("17-50-59") |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 175)])
      assert s.flags == ["camera_changed"]
      assert s.relative_width == Float.round(114 / 175, 4)
    end

    test "a panel of the wrong shape is flagged" do
      # 2026-12-04 21:22:06: a dark Statehelm split the panel in two and only
      # a 394 px wide piece was found (fixed in the scanner since).
      s =
        built("17-50-59")
        |> Map.put(:panel, %{"x" => 2067, "y" => 298, "w" => 394, "h" => 462})
        |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])

      assert s.flags == ["panel_shape"]
    end

    test "a rotated camera (side view) is flagged" do
      s =
        built("17-50-59")
        |> Map.update!(:silhouette, &Map.merge(&1, %{"width" => 300, "height" => 250}))
        |> Map.put(:width, 300)
        |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])

      assert s.flags == ["not_head_on"]
    end

    test "an extra view: name and stat checks, no size" do
      s =
        built("17-50-59")
        |> Screenshots.as_view()
        |> Screenshots.judge([])

      assert s.kind == "view"
      assert s.flags == []
      assert s.width == nil and s.relative_width == nil
      assert "extra view (no size measured)" in s.notes

      s =
        built("17-50-59", fn t -> put_in(t.stats["toughness"], 44) end)
        |> Screenshots.as_view()
        |> Screenshots.judge([])

      assert s.flags == ["stats_differ"]
    end

    test "an unknown horse cut off by the panel edge" do
      s = built("19-48-46") |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])
      assert s.horse == nil
      assert "unknown_horse" in s.flags
      assert "touches_edge" in s.flags
    end

    test "stats that differ from the registry are flagged; missing ones are filled" do
      s =
        built("17-50-59", fn t -> put_in(t.stats["toughness"], 44) end)
        |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])

      assert "stats_differ" in s.flags
      assert "toughness 44 on screen, 43 recorded" in s.notes

      s = built("17-43-58") |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])
      assert s.flags == []
      assert s.fill["temperament"] == 48
      assert map_size(s.fill) == 7
    end

    test "incomplete stats and an open settings menu are flagged" do
      s =
        built("17-50-59", fn t -> %{t | missing: ["virility"]} end)
        |> Map.put(:menu_open, true)
        |> Screenshots.judge([ref(~U[2026-12-04 17:43:30Z], 167)])

      assert "stats_incomplete" in s.flags
      assert "menu_open" in s.flags
    end
  end

  # Runs the real scanner on copies of up to six screenshots currently in
  # Nick's folder (never the originals; nothing is moved to the Trash).
  @tag :local
  @tag :tmp_dir
  test "imports real screenshots end to end", %{tmp_dir: tmp} do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    src = Path.expand("~/Library/Application Support/unity.Elder Game.Project Gorgon/Screenshots")
    shots = Path.join(tmp, "shots")
    images = Path.join(tmp, "images")
    File.mkdir_p!(shots)

    available =
      src |> File.ls!() |> Enum.filter(&Screenshots.taken_at/1) |> Enum.sort() |> Enum.take(6)

    if available == [], do: flunk("no screenshots in #{src}")
    for n <- available, do: File.cp!(Path.join(src, n), Path.join(shots, n))
    File.write!(Path.join(shots, "notes.txt"), "not a screenshot")

    report = Screenshots.import_dir(dir: shots, images_dir: images, keep: true)
    assert Report.messages(report, :error) == []
    rows = Repo.all(Screenshot)
    assert length(rows) == length(available)
    refute Enum.any?(rows, & &1.trashed)

    for r <- rows, r.kind == "preview", r.panel do
      assert {r.panel["w"], r.panel["h"]} == {751, 462}
      assert File.exists?(r.crop_path)
    end

    # The copies are never moved.
    for n <- available, do: assert(File.exists?(Path.join(shots, n)))

    # A second run scans nothing new.
    again = Screenshots.import_dir(dir: shots, images_dir: images, keep: true)
    assert again.counts[:screenshots_seen_before] == length(available)
  end
end

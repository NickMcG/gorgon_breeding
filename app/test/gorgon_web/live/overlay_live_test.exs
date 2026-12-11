defmodule GorgonWeb.OverlayLiveTest do
  use GorgonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Gorgon.{Fixtures, Importer}

  @moduletag :tmp_dir

  # Copies of the fixture CSVs in a temporary data folder, imported; the
  # pages write to the copies.
  # The fixture pregnancy started a day ago (so it is mid-gestation whenever
  # the tests run); it is due 3 h 24 min + 3 days after the start.
  defp started, do: Gorgon.Overlay.now() |> NaiveDateTime.add(-1, :day) |> Map.put(:second, 0)
  defp stamp(t), do: t |> NaiveDateTime.to_string() |> String.slice(0, 16)

  setup %{tmp_dir: dir} do
    File.cp!(Fixtures.stats_csv(), Path.join(dir, "horse_stats.csv"))
    start = started()

    File.write!(Path.join(dir, "matings.csv"), """
    date,sire,dam,result,success_chance,male_chance,foal,notes,started_at
    #{NaiveDateTime.to_date(start)},Baby Horse 197,Baby Horse 199,pregnant,,,,,#{stamp(start)}
    """)

    previous = Application.get_env(:gorgon, :data_dir)
    Application.put_env(:gorgon, :data_dir, dir)
    on_exit(fn -> Application.put_env(:gorgon, :data_dir, previous) end)

    Importer.run(
      exports: Fixtures.exports_dir(),
      stats: Path.join(dir, "horse_stats.csv"),
      matings: Path.join(dir, "matings.csv")
    )

    %{dir: dir, start: start}
  end

  test "Now: an open pregnancy with its due time; Born records the foal", %{
    conn: conn,
    dir: dir,
    start: start
  } do
    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "pregnant"
    due = start |> NaiveDateTime.add(3 * 24 * 60 + 3 * 60 + 24, :minute)
    assert html =~ GorgonWeb.Fmt.clock(due)

    view |> element("button", "Born") |> render_click()
    view |> form("#born", %{foal: ""}) |> render_submit()

    assert File.read!(Path.join(dir, "matings.csv")) =~
             "#{NaiveDateTime.to_date(start)},Baby Horse 197,Baby Horse 199,foal,,,,,#{stamp(start)}"

    refute render(view) =~ "Born"
  end

  test "Now: a started mating shows up with its countdown and result buttons", %{
    conn: conn,
    dir: dir
  } do
    {:ok, view, _} = live(conn, ~p"/")
    {:ok, _, _} = Gorgon.Overlay.start_mating("Baby Horse 188", "Baby Horse 207")

    html = render(view)
    assert html =~ "mating"
    assert html =~ "ends in 3h 2"
    assert File.read!(Path.join(dir, "matings.csv")) =~ "Baby Horse 188,Baby Horse 207,pending"

    view
    |> element(~s(button[phx-value-dam="Baby Horse 207"][phx-value-result="none"]))
    |> render_click()

    assert File.read!(Path.join(dir, "matings.csv")) =~ "Baby Horse 188,Baby Horse 207,none"
    # 188 recovers after any attempt; 207 after a failed one.
    assert render(view) =~ "Busy or recovering"
  end

  test "Stable: verdicts, and Release marks the horse released", %{conn: conn, dir: dir} do
    {:ok, view, html} = live(conn, ~p"/stable")
    assert html =~ "Keep"
    assert html =~ "Release candidates"

    view
    |> element(~s(button[phx-value-name="Baby Horse 207"]))
    |> render_click()

    assert File.read!(Path.join(dir, "horse_stats.csv")) =~
             ~r/Baby Horse 207,female,Standardbred,[^\n]*,released,\d{4}-\d{2}-\d{2}/

    refute render(view) =~ ~s(phx-value-name="Baby Horse 207")
  end

  test "Horse: stats beside the model, parents", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/horses/Baby Horse 220")
    assert html =~ "Baby Horse 220"
    assert html =~ "Toughness"
    assert html =~ "Father"
  end

  test "Plan: says when the background plan is not running", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/plan")
    assert html =~ "Plan not running"
  end

  test "horse images: no path outside the images folder", %{conn: conn} do
    assert conn |> get("/horse-images/../../etc/passwd") |> response(404)
  end

  test "Inbox: a new screenshot is listed, reviewed and kept", %{conn: conn, dir: dir} do
    shot =
      Gorgon.Repo.insert!(%Gorgon.Registry.Screenshot{
        file_name: "Gorgon-2026-12-09-15-00-00Z.png",
        taken_at: ~U[2026-12-09 15:00:00Z],
        kind: "preview",
        background: "beige",
        relative_width: 0.95,
        text: %{
          "name" => "Baby Horse 229",
          "breed" => "Standardbred",
          "sex" => "female",
          "father" => "Baby Horse 197",
          "mother" => "Baby Horse 199",
          "stats" => %{"temperament" => 60, "virility" => 50},
          "capped" => [],
          "missing" => []
        },
        flags: ["stats_incomplete"],
        notes: ["not read: toughness"],
        review: "pending"
      })

    {:ok, _, html} = live(conn, ~p"/")
    assert html =~ "in the inbox to review"

    {:ok, _, html} = live(conn, ~p"/inbox")
    assert html =~ "Baby Horse 229"
    assert html =~ "stats_incomplete"

    {:ok, view, html} = live(conn, ~p"/inbox/#{shot.id}")
    assert html =~ "new row in horse_stats.csv"
    assert html =~ "stays in Screenshots"

    view |> form("form", %{f: %{toughness: "33"}}) |> render_submit()

    assert File.read!(Path.join(dir, "horse_stats.csv")) =~
             "Baby Horse 229,female,Standardbred,Baby Horse 197,Baby Horse 199,60,33,,,,,50,active"

    # The open 197 x 199 pregnancy produced her.
    assert File.read!(Path.join(dir, "matings.csv")) =~ "Baby Horse 199,foal,,,Baby Horse 229"
  end

  test "Strip: free slots and a link back to Now; the collapse button is shell-only", %{
    conn: conn
  } do
    {:ok, _, html} = live(conn, ~p"/strip")
    assert html =~ ~s(data-shell="expand")
    assert html =~ ~r/slots?</

    {:ok, _, html} = live(conn, ~p"/")
    assert html =~ ~s(data-shell="collapse")
    assert html =~ "shell-only"
  end

  test "Wild: a new wild export is listed with a verdict, the card records sex and headgear, the strip badge opens Wild",
       %{conn: conn, dir: dir} do
    {:ok, _, html} = live(conn, ~p"/wild")
    assert html =~ "Export a wild horse"

    path = Path.join(dir, "Genes_WildHorse.txt")
    File.write!(path, Fixtures.wild_export())
    Gorgon.Importer.Exports.import_file(path, archive_dir: Path.join(dir, "archive"))
    [e] = Gorgon.Overlay.Wild.list()

    {:ok, _, html} = live(conn, ~p"/wild")
    assert html =~ "To decide (1)"
    assert html =~ ~r/capture|maybe|skip/

    {:ok, view, html} = live(conn, ~p"/wild/#{e.id}")
    assert html =~ "Wild horse #{e.id}"
    assert html =~ "As a male"
    assert html =~ "Missing"

    html =
      view
      |> form("form", %{
        f: %{sex: "female", breed: "", headgear: "antlers", notes: "near the lake"}
      })
      |> render_change()

    refute html =~ "As a male"
    assert File.read!(Path.join(dir, "wild_horses.csv")) =~ ",female,,antlers,open,,near the lake"

    {:ok, _, html} = live(conn, ~p"/strip")
    assert html =~ "1 wild"
    assert html =~ ~s(data-path="/wild")

    {:ok, view, _} = live(conn, ~p"/wild/#{e.id}")
    view |> element("button", "Passed") |> render_click()
    assert_patch(view, ~p"/wild")

    {:ok, _, html} = live(conn, ~p"/strip")
    refute html =~ " wild"
  end

  test "the game's cap on open matings: shown on Now and the strip, and no suggestion at the cap",
       %{conn: conn} do
    previous = Application.get_env(:gorgon, :max_open_matings)
    on_exit(fn -> Application.put_env(:gorgon, :max_open_matings, previous) end)

    # The fixture log has one open pregnancy.
    assert %{open_matings: 1, max_open_matings: 5} = s = Gorgon.Overlay.status()
    assert s.starts == min(s.slots, 4) |> max(0)

    Application.put_env(:gorgon, :max_open_matings, 1)
    assert Gorgon.Overlay.status().starts == 0

    {:ok, _, html} = live(conn, ~p"/")
    assert html =~ "1/1 open matings"

    {:ok, _, html} = live(conn, ~p"/strip")
    assert html =~ "1/1 bred"
  end

  test "Model: the refit beside the active fit; Activate makes it active; Now shows the notice until then",
       %{conn: conn} do
    {:ok, now, _} = live(conn, ~p"/")
    assert render_async(now, 10_000) =~ "is ready to review"

    {:ok, view, _} = live(conn, ~p"/model")
    html = render_async(view, 10_000)
    assert html =~ "Stat formula"
    assert html =~ "points per gene"

    html = view |> element("button[phx-value-kind=stats]") |> render_click()
    assert html =~ "Activated #"

    assert render_async(view, 10_000) =~
             "Up to date: a refit on the current data gives the active fit."

    {:ok, now, _} = live(conn, ~p"/")
    refute render_async(now, 10_000) =~ "is ready to review"
  end

  test "chances shown in game: a check row, a mismatch is reported, an open mating gets them",
       %{dir: dir} do
    alias Gorgon.Overlay
    log = Path.join(dir, "matings.csv")
    exp = Overlay.expected_chances("Baby Horse 188", "Baby Horse 207")
    assert %{success: _, male: _} = exp

    assert {:ok, %{misses: [], on_open_mating: false, how: :appended}} =
             Overlay.record_chances(
               "Baby Horse 188",
               "Baby Horse 207",
               "#{exp.success}%",
               exp.male
             )

    assert File.read!(log) =~
             ~r/Baby Horse 188,Baby Horse 207,checked,[\d.]+,[\d.]+,,read in game,/

    assert {:ok, %{misses: [{"success", shown, want}]}} =
             Overlay.record_chances(
               "Baby Horse 188",
               "Baby Horse 207",
               exp.success + 10,
               exp.male,
               "moon?"
             )

    assert shown == exp.success + 10 and want == exp.success

    # Started without reading the chances: they go on that row.
    {:ok, _, _} = Overlay.start_mating("Baby Horse 197", "Baby Horse 207")
    before = length(String.split(File.read!(log), "\n"))

    assert {:ok, %{on_open_mating: true, how: :updated}} =
             Overlay.record_chances("Baby Horse 197", "Baby Horse 207", "70", "60")

    assert length(String.split(File.read!(log), "\n")) == before
    assert File.read!(log) =~ ~r/Baby Horse 197,Baby Horse 207,pending,70\.00,60\.00,/

    assert {:error, msg} = Overlay.record_chances("Baby Horse 197", "Baby Horse 207", "abc", "60")
    assert msg =~ "success"
    assert {:error, _} = Overlay.record_chances("Baby Horse 199", "Baby Horse 207", "70", "60")
  end

  test "Now: the chances form shows the formula and saves a reading", %{conn: conn, dir: dir} do
    {:ok, view, _} = live(conn, ~p"/")

    html =
      view
      |> form("#chances", %{c: %{sire: "Baby Horse 188", dam: "Baby Horse 207"}})
      |> render_change()

    assert html =~ "Formula today: success"

    exp = Gorgon.Overlay.expected_chances("Baby Horse 188", "Baby Horse 207")

    html =
      view
      |> form("#chances", %{
        c: %{sire: "Baby Horse 188", dam: "Baby Horse 207", success: exp.success, male: exp.male}
      })
      |> render_submit()

    assert html =~ "matches the formula"
    assert File.read!(Path.join(dir, "matings.csv")) =~ "Baby Horse 188,Baby Horse 207,checked"
  end

  test "Now: with the stable full, waiting matings get a release suggestion with a Release button",
       %{conn: conn, dir: dir} do
    alias Gorgon.Overlay

    # Leave no free slot: slots = total - active - foals on the way.
    previous = Application.get_env(:gorgon, :stable_slots)
    on_exit(fn -> Application.put_env(:gorgon, :stable_slots, previous) end)
    status = Overlay.status()
    Application.put_env(:gorgon, :stable_slots, previous - status.slots)
    status = Overlay.status()
    assert status.slots == 0

    waiting = %{sire: "Baby Horse 188", dam: "Baby Horse 207", gain: 3.0, value: 200.0}
    plan = %{round: [], round_if_room: [waiting]}

    r = Overlay.release_suggestion(plan, status)
    assert r.needed == 1
    assert [pick] = r.picks
    # Never a horse in the waiting mating or the open pregnancy (197 x 199).
    refute pick.name in ["Baby Horse 188", "Baby Horse 207", "Baby Horse 197", "Baby Horse 199"]

    # Nothing waits when a slot is free or nothing is suggested.
    assert Overlay.release_suggestion(plan, %{status | slots: 1}) == nil
    assert Overlay.release_suggestion(%{round: [], round_if_room: []}, status) == nil

    {:ok, view, _} = live(conn, ~p"/")

    send(
      view.pid,
      {:plan, %{result: plan, computed_at: Overlay.now(), running: false, error: nil}}
    )

    html = render_async(view, 10_000)
    assert html =~ "Stable full: 1 mating waits for a slot"
    assert html =~ "188 × 207"

    view |> element("button[phx-value-name='#{pick.name}']", "Release") |> render_click()
    assert File.read!(Path.join(dir, "horse_stats.csv")) =~ ~r/#{pick.name},.*,released,\d{4}-/
  end

  test "Stable: Free up slots lists the best N to release, never a horse in an open mating",
       %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/stable")
    assert html =~ "Free up slots"
    refute html =~ "Best 3 to release"

    html = view |> element("button[phx-value-n='3']") |> render_click()
    assert html =~ "Best 3 to release"

    {:ok, r} = Gorgon.Overlay.release_picks(3)
    assert length(r.picks) + r.short == 3
    names = Enum.map(r.picks, & &1.name)
    # The fixture's open pregnancy is 197 x 199.
    refute "Baby Horse 197" in names or "Baby Horse 199" in names
    for n <- names, do: assert(html =~ "phx-value-name=\"#{n}\"")

    # Clicking the same number again closes the list.
    refute view |> element("button[phx-value-n='3']") |> render_click() =~ "Best 3 to release"
  end

  test "a horse without a genome is named on Stable and in the Inbox, not silently skipped",
       %{conn: conn, dir: dir} do
    # A recorded horse whose genes were never exported.
    File.write!(
      Path.join(dir, "horse_stats.csv"),
      File.read!(Path.join(dir, "horse_stats.csv")) <>
        "Baby Horse 231,male,Standardbred,Baby Horse 197,Baby Horse 199,36,31,33,61,50,8,40,active,,,,,,,,\n"
    )

    Gorgon.Importer.Stats.import_file(
      Path.join(dir, "horse_stats.csv"),
      Gorgon.Importer.Report.new()
    )

    assert "Baby Horse 231" in Gorgon.Overlay.Inbox.missing_genes()

    {:ok, view, html} = live(conn, ~p"/stable")
    assert html =~ "Not evaluated (no genes exported): 231"

    assert view |> element("button[phx-value-n='1']") |> render_click() =~
             "Not ranked (no genes exported): 231"

    {:ok, _, html} = live(conn, ~p"/inbox")
    assert html =~ "No genes yet (1)"
  end

  test "Fold-in: from a wild card (sex asked first) and from a horse's page", %{
    conn: conn,
    dir: dir
  } do
    path = Path.join(dir, "Genes_WildHorse.txt")
    File.write!(path, Fixtures.wild_export())
    Gorgon.Importer.Exports.import_file(path, archive_dir: Path.join(dir, "archive"))
    [e] = Gorgon.Overlay.Wild.list()

    {:ok, _, html} = live(conn, ~p"/wild/#{e.id}")
    assert html =~ "Plan a fold-in"

    {:ok, view, _} = live(conn, "/fold?wild=#{e.id}")
    html = render_async(view, 10_000)
    assert html =~ "Sex not set on the card"
    assert html =~ "Set its sex first"

    {:ok, view, _} = live(conn, "/fold?wild=#{e.id}&sex=female")
    html = render_async(view, 10_000)
    assert html =~ "With today&#39;s stable"
    assert html =~ "Keep fillies carrying the alleles (back to 197)"
    assert html =~ "With a 197-level mare (hypothetical)"
    assert html =~ "colts carrying the alleles (back to a 197-level mare)"
    assert html =~ ~r/Done within \d generations: \d+%/

    # Unticking every allele keeps the plan and asks for one.
    html = view |> element("#alleles") |> render_change(%{"a" => [""]})
    assert html =~ "tick at least one"

    {:ok, _, html} = live(conn, ~p"/horses/Baby Horse 197")
    assert html =~ "Plan a fold-in from this horse"

    {:ok, view, _} = live(conn, "/fold?horse=Baby+Horse+197")
    html = render_async(view, 10_000)
    assert html =~ "Fold-in: Baby Horse 197"
    assert html =~ ~r/Alleles to fold in|nothing to fold in/
  end

  test "Now: a suggested pair with a horse still mating or recovering is flagged", %{
    conn: conn,
    dir: dir
  } do
    alias Gorgon.Overlay

    # 188 started a mating with 207 an hour ago (busy 3 h 24 min, then
    # recovering 2 h 38 min); 201 failed a mating 2 hours ago (recovering).
    now = Overlay.now() |> Map.put(:second, 0)
    hour_ago = NaiveDateTime.add(now, -1, :hour)
    two_ago = NaiveDateTime.add(now, -2, :hour)

    File.write!(
      Path.join(dir, "matings.csv"),
      File.read!(Path.join(dir, "matings.csv")) <>
        "#{NaiveDateTime.to_date(hour_ago)},Baby Horse 188,Baby Horse 207,pending,,,,,#{stamp(hour_ago)}\n" <>
        "#{NaiveDateTime.to_date(two_ago)},Baby Horse 197,Baby Horse 201,none,,,,,#{stamp(two_ago)}\n"
    )

    Gorgon.Importer.run(matings: Path.join(dir, "matings.csv"))
    status = Overlay.status()

    assert %{doing: {:mating, "Baby Horse 207"}, ready: ready} =
             Overlay.busy("Baby Horse 188", status)

    assert NaiveDateTime.diff(ready, hour_ago, :minute) == 204 + 158
    assert %{doing: :recovering} = Overlay.busy("Baby Horse 201", status)
    assert Overlay.busy("Baby Horse 1267", status) == nil

    plan = %{
      round: [
        %{sire: "Baby Horse 188", dam: "Baby Horse 201", gain: 3.0, value: 200.0, mating: nil}
      ],
      round_if_room: []
    }

    {:ok, view, _} = live(conn, ~p"/")

    send(
      view.pid,
      {:plan, %{result: plan, computed_at: Overlay.now(), running: false, error: nil}}
    )

    html = render(view)
    assert html =~ "⚠ 188 busy: mating with 207 for 2h 2"
    assert html =~ "can mate again at"
    assert html =~ "⚠ 201 recovering: can mate again at"

    assert html =~
             "188 is still mating with 207. 201 is still recovering. Start 188 × 201 anyway?"
  end
end

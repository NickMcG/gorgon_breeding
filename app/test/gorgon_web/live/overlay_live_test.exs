defmodule GorgonWeb.OverlayLiveTest do
  use GorgonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Gorgon.{Fixtures, Importer}

  @moduletag :tmp_dir

  # Copies of the fixture CSVs in a temporary data folder, imported; the
  # pages write to the copies.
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

  test "Now: an open pregnancy with its due time; Born records the foal", %{conn: conn, dir: dir} do
    {:ok, view, html} = live(conn, ~p"/")
    assert html =~ "pregnant"
    # 09:00 + 3 h 24 min + 3 days.
    assert html =~ "Thu 12:24"

    view |> element("button", "Born") |> render_click()
    view |> form("form", %{foal: ""}) |> render_submit()

    assert File.read!(Path.join(dir, "matings.csv")) =~
             "2026-12-07,Baby Horse 197,Baby Horse 199,foal,,,,,2026-12-07 09:00"

    refute render(view) =~ "Born"
  end

  test "Now: a started mating shows up with its countdown and result buttons", %{conn: conn, dir: dir} do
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

    assert File.read!(Path.join(dir, "horse_stats.csv")) =~ ~r/Baby Horse 207,female,Standardbred,[^\n]*,released,\d{4}-\d{2}-\d{2}/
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
end

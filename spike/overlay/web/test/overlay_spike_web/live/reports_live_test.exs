defmodule OverlaySpikeWeb.ReportsLiveTest do
  # Not async: tests change the :reports_dir app env.
  use OverlaySpikeWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import OverlaySpike.ReportsFixtures

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    prev = Application.get_env(:overlay_spike, :reports_dir)
    Application.put_env(:overlay_spike, :reports_dir, dir)
    on_exit(fn -> Application.put_env(:overlay_spike, :reports_dir, prev) end)
    :ok
  end

  test "lists files and shows newest entity", %{conn: conn, tmp_dir: dir} do
    write_files(dir, [
      {"Genes_BabyHorse197.txt", genome("Baby Horse 197"), 1_000},
      {"Genes_BabyHorse220.txt", genome("Baby Horse 220"), 2_000}
    ])

    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#newest-entity", "Baby Horse 220")
    assert has_element?(view, "#report-files li[data-name='Genes_BabyHorse197.txt']")
    assert has_element?(view, "#report-files li[data-name='Genes_BabyHorse220.txt']")
  end

  test "picks up a new export on refresh", %{conn: conn, tmp_dir: dir} do
    write_files(dir, [{"Genes_BabyHorse197.txt", genome("Baby Horse 197"), 1_000}])
    {:ok, view, _html} = live(conn, ~p"/")
    refute has_element?(view, "#report-files li[data-name='Genes_WildHorse.txt']")

    write_files(dir, [{"Genes_WildHorse.txt", genome("Wild Horse"), 2_000}])
    send(view.pid, :refresh)

    assert has_element?(view, "#newest-entity", "Wild Horse")
    assert has_element?(view, "#report-files li[data-name='Genes_WildHorse.txt']")
  end

  test "shows an error when the folder is missing", %{conn: conn, tmp_dir: dir} do
    Application.put_env(:overlay_spike, :reports_dir, Path.join(dir, "missing"))
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#reports-error")
  end
end

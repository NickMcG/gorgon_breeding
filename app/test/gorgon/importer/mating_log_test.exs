defmodule Gorgon.Importer.MatingLogTest do
  use ExUnit.Case, async: true

  alias Gorgon.Importer.{MatingLog, Matings}

  @moduletag :tmp_dir

  @csv """
  date,sire,dam,result,success_chance,male_chance,foal,notes,started_at
  2026-12-04,Baby Horse 188,Baby Horse 207,checked,59.50,70.00,,,
  2026-12-04,Baby Horse 197,Baby Horse 199,pregnant,,,,second attempt; saved prediction #2,
  2026-12-07,Baby Horse 226,Baby Horse 221,pending,,,,,2026-12-07 14:05
  """

  setup %{tmp_dir: dir} do
    path = Path.join(dir, "matings.csv")
    File.write!(path, @csv)
    %{path: path}
  end

  defp lines(path), do: path |> File.read!() |> String.split("\n")

  test "pending becomes pregnant in place; other lines unchanged", %{path: path} do
    assert {:updated, _} =
             MatingLog.record(path, %{
               sire: "Baby Horse 226",
               dam: "Baby Horse 221",
               result: "pregnant"
             })

    [h, a, b, c, ""] = lines(path)
    [h0, a0, b0, _, ""] = String.split(@csv, "\n")
    assert {h, a, b} == {h0, a0, b0}
    assert c == "2026-12-07,Baby Horse 226,Baby Horse 221,pregnant,,,,,2026-12-07 14:05"
  end

  test "pregnant becomes foal, with the foal's name and a note", %{path: path} do
    MatingLog.record(path, %{
      sire: "Baby Horse 197",
      dam: "Baby Horse 199",
      result: "foal",
      foal: "Baby Horse 227",
      notes: "born 2026-12-07"
    })

    assert Enum.at(lines(path), 2) ==
             "2026-12-04,Baby Horse 197,Baby Horse 199,foal,,,Baby Horse 227," <>
               "second attempt; saved prediction #2; born 2026-12-07,"
  end

  test "keeps CRLF line endings (files saved by a spreadsheet app)", %{path: path} do
    # CRLF, except the last row (appended by another tool with LF).
    [h, a, b, c, ""] = String.split(@csv, "\n")
    File.write!(path, Enum.join([h, a, b], "\r\n") <> "\r\n" <> c <> "\n")

    MatingLog.record(path, %{sire: "Baby Horse 226", dam: "Baby Horse 221", result: "none"})

    text = File.read!(path)

    assert String.ends_with?(
             text,
             "2026-12-07,Baby Horse 226,Baby Horse 221,none,,,,,2026-12-07 14:05\r\n"
           )

    assert text |> String.split("\r\n") |> length() == 5
    refute String.contains?(String.replace(text, "\r\n", ""), "\n")
  end

  test "a closed pair, or a result that cannot follow, appends a dated row", %{path: path} do
    assert {:appended, _} =
             MatingLog.record(path, %{
               sire: "Baby Horse 188",
               dam: "Baby Horse 207",
               result: "checked",
               success_chance: 59.5,
               male_chance: 70.0,
               date: ~D[2026-12-08],
               notes: "again, with a comma"
             })

    assert {:appended, _} =
             MatingLog.record(path, %{
               sire: "Baby Horse 197",
               dam: "Baby Horse 199",
               result: "pending",
               date: ~D[2026-12-08],
               started_at: ~N[2026-12-08 09:30:00]
             })

    ls = lines(path)
    assert length(ls) == 7 and List.last(ls) == ""

    assert Enum.at(ls, 4) ==
             ~s(2026-12-08,Baby Horse 188,Baby Horse 207,checked,59.50,70.00,,"again, with a comma",)

    assert Enum.at(ls, 5) ==
             "2026-12-08,Baby Horse 197,Baby Horse 199,pending,,,,,2026-12-08 09:30"

    # The file still imports as CSV with the same columns.
    rows = path |> File.read!() |> Gorgon.Importer.CSV.parse_string()
    assert Enum.all?(rows, &(length(&1) == 9))
  end

  test "a new pending row is stamped with the current time", %{path: path} do
    {:appended, row} =
      MatingLog.record(path, %{sire: "Baby Horse 197", dam: "Baby Horse 207", result: "pending"})

    {:ok, t} = Matings.started_at(row["started_at"])
    assert abs(NaiveDateTime.diff(NaiveDateTime.local_now(), t)) < 120
  end

  test "an 8-column file gains a blank started_at column on first write", %{path: path} do
    File.write!(path, """
    date,sire,dam,result,success_chance,male_chance,foal,notes\r
    2026-12-04,Baby Horse 188,Baby Horse 207,checked,59.50,70.00,,\r
    2026-12-07,Baby Horse 226,Baby Horse 221,pending,,,,\r
    """)

    MatingLog.record(path, %{sire: "Baby Horse 226", dam: "Baby Horse 221", result: "pregnant"})

    assert File.read!(path) == """
           date,sire,dam,result,success_chance,male_chance,foal,notes,started_at\r
           2026-12-04,Baby Horse 188,Baby Horse 207,checked,59.50,70.00,,,\r
           2026-12-07,Baby Horse 226,Baby Horse 221,pregnant,,,,,\r
           """
  end

  test "the same result again updates the open row (fills started_at, adds notes)", %{path: path} do
    File.write!(path, """
    date,sire,dam,result,success_chance,male_chance,foal,notes,started_at\r
    2026-12-07,Baby Horse 197,Baby Horse 220,pregnant,,,,foal due 2026-12-10,\r
    """)

    assert {:updated, _} =
             MatingLog.record(path, %{
               sire: "Baby Horse 197",
               dam: "Baby Horse 220",
               result: "pregnant",
               notes: "start worked back",
               started_at: ~N[2026-12-07 07:56:00]
             })

    assert File.read!(path) == """
           date,sire,dam,result,success_chance,male_chance,foal,notes,started_at\r
           2026-12-07,Baby Horse 197,Baby Horse 220,pregnant,,,,foal due 2026-12-10; start worked back,2026-12-07 07:56\r
           """
  end

  test "started_at values parse as local time" do
    assert Matings.started_at("2026-12-08 09:30") == {:ok, ~N[2026-12-08 09:30:00]}
    assert Matings.started_at("") == {:ok, nil}
    assert {:error, _} = Matings.started_at("tomorrow")
  end
end

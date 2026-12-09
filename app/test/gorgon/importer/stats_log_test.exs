defmodule Gorgon.Importer.StatsLogTest do
  use ExUnit.Case, async: true

  alias Gorgon.Importer.StatsLog

  @moduletag :tmp_dir

  # The real header; CRLF as saved by a spreadsheet app.
  @header "name,sex,breed,sire,dam,temperament,toughness,ruggedness,enthusiasm,friendliness,intelligence,virility,status,released_on,height_vs_197,coat,markings,mane,effects,horns,notes"

  setup %{tmp_dir: dir} do
    path = Path.join(dir, "horse_stats.csv")

    File.write!(
      path,
      Enum.join(
        [
          @header,
          "Baby Horse 207,female,Standardbred,,Wild Horse Female 02B1,28,4,3,36,42,2,15,active,,,,,,,none,\"mother shown in game; father not shown\"",
          "Baby Horse 224,male,Plateau Pony,Baby Horse 188,Baby Horse 221,0,37,57,62,70,27,42,active,,,,,,,none,"
        ],
        "\r\n"
      ) <> "\r\n"
    )

    %{path: path}
  end

  test "release changes only that row; the rest stays byte for byte", %{path: path} do
    before = File.read!(path)
    assert {:ok, row} = StatsLog.release(path, "Baby Horse 224", ~D[2026-12-08])
    assert row["status"] == "released" and row["released_on"] == "2026-12-08"

    [h, a, b, ""] = String.split(File.read!(path), "\r\n")
    [h0, a0, _, ""] = String.split(before, "\r\n")
    assert {h, a} == {h0, a0}

    assert b ==
             "Baby Horse 224,male,Plateau Pony,Baby Horse 188,Baby Horse 221,0,37,57,62,70,27,42,released,2026-12-08,,,,,,none,"
  end

  test "add a horse; refuse duplicates, unknown horses and unknown columns", %{path: path} do
    assert {:ok, _} =
             StatsLog.add(path, %{
               "name" => "Baby Horse 229",
               "sex" => "female",
               "breed" => "Standardbred",
               "virility" => 61,
               "notes" => "read from screenshot, checked"
             })

    assert File.read!(path)
           |> String.ends_with?(
             "Baby Horse 229,female,Standardbred,,,,,,,,,61,,,,,,,,,\"read from screenshot, checked\"\r\n"
           )

    assert {:error, {:exists, _}} = StatsLog.add(path, %{"name" => "Baby Horse 229"})
    assert {:error, {:unknown_horse, _}} = StatsLog.update(path, "Nobody", %{"coat" => "bay"})

    assert {:error, {:unknown_columns, ["colour"]}} =
             StatsLog.update(path, "Baby Horse 207", %{"colour" => "bay"})
  end
end

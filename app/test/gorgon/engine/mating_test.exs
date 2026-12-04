defmodule Gorgon.Engine.MatingTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.Mating
  alias Gorgon.Fixtures

  # Virility (sires) / Fertility (mares) as the game showed them.
  @stat %{
    "Baby Horse 188" => 55,
    "Baby Horse 223" => 31,
    "Wild Horse Female 02B1" => 38,
    "Wild Horse St Female" => 14,
    "Wild Horse Cl Female" => 15,
    "Baby Horse 207" => 15,
    "Baby Horse 220" => 34,
    "Baby Horse 221" => 30
  }

  defp readings do
    [header | rows] =
      Fixtures.matings_csv()
      |> File.read!()
      |> Gorgon.Importer.CSV.parse_string(skip_headers: false)

    rows
    |> Enum.map(&(Enum.zip(header, &1) |> Map.new()))
    |> Enum.filter(&(&1["success_chance"] != ""))
  end

  # Verified rule: every chance Nick read in game (2026-12-04) matches exactly.
  test "the formulas reproduce all 12 readings to the hundredth" do
    rs = readings()
    assert length(rs) == 12

    for r <- rs do
      v = @stat[r["sire"]]
      f = @stat[r["dam"]]
      {success, ""} = Float.parse(r["success_chance"])
      {male, ""} = Float.parse(r["male_chance"])

      assert_in_delta Mating.success(v, f), success, 1.0e-9, "#{r["sire"]} x #{r["dam"]}"
      assert_in_delta Mating.male(v, f), male, 1.0e-9, "#{r["sire"]} x #{r["dam"]}"
    end
  end

  test "both parents raise success; the stronger parent tilts the foal's sex" do
    assert Mating.success(85, 62) == 78.75
    assert Mating.male(85, 14) > 50
    assert Mating.male(14, 85) < 50
    assert Mating.male(40, 40) == 50.0
  end

  test "no chance without both stats" do
    assert Mating.chances(nil, 30) == nil
    assert %{success: 42.0, male: 50.0} = Mating.chances(0, 0)
  end
end

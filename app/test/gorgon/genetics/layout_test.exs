defmodule Gorgon.Genetics.LayoutTest do
  use ExUnit.Case, async: true

  alias Gorgon.Genetics.Layout
  alias Gorgon.Species.Horse

  @layout Horse.layout()

  test "horse genome: 48 chromosomes, 1,576 positions, verified lengths" do
    assert Layout.chromosome_count(@layout) == 48
    assert @layout.total == 1576
    assert Enum.take(@layout.lengths, 8) == [24, 44, 48, 16, 24, 40, 40, 20]

    for cycle <- Enum.chunk_every(Enum.drop(@layout.lengths, 8), 4),
        do: assert(cycle == [20, 28, 42, 42])
  end

  test "coordinates: 08B2 is chromosome 8 position 6, and every index round-trips" do
    assert Layout.parse_coord("08B2") == {:ok, {8, 6}}
    assert Layout.parse_coord("9E4") == {:ok, {9, 20}}
    assert Layout.coord(8, 6) == "08B2"
    assert Layout.coord(47, 42) == "47K2"
    assert Layout.parse_coord("08Z9") == {:error, {:bad_coord, "08Z9"}}

    for i <- 0..(@layout.total - 1) do
      coord = Layout.coord_of_index(@layout, i)
      assert Layout.index_of_coord(@layout, coord) == {:ok, i}
    end
  end

  test "positions outside a chromosome are rejected" do
    assert_raise ArgumentError, fn -> Layout.index(@layout, 4, 17) end
    assert_raise ArgumentError, fn -> Layout.index(@layout, 49, 1) end
  end

  test "breed switch chromosomes match the verified mapping" do
    assert Map.new(Horse.breeds(), &{&1.name, &1.switch_chromosome}) == %{
             "Standardbred" => 9,
             "Kurbone" => 13,
             "Ilmarian" => 17,
             "Plateau Pony" => 21,
             "Satincoat" => 25,
             "Statehelm" => 29,
             "Blanketed" => 33,
             "Leopard" => 37,
             "Paint" => 41,
             "Calico" => 45
           }

    assert %{priority: 1, threshold: 12} = Horse.breed("Standardbred")
  end

  test "horn region is CR 8 plus positions 29-42 of each breed's 4th chromosome (160)" do
    horn = Horse.region(:horn)
    assert length(horn) == 160
    assert Enum.take(horn, 20) == Layout.range(@layout, 8)
    assert Layout.coord_of_index(@layout, Enum.at(horn, 20)) == "12H1"
    assert Layout.coord_of_index(@layout, List.last(horn)) == "48K2"
  end

  test "scale region is CR 3 plus positions 1-28 of each breed's 4th chromosome" do
    assert length(Horse.region(:scale)) == 48 + 10 * 28
  end
end

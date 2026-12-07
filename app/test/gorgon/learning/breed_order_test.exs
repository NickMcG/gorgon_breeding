defmodule Gorgon.Learning.BreedOrderTest do
  use ExUnit.Case, async: true

  alias Gorgon.Learning.BreedOrder

  defp horse(label, counts), do: %{label: label, counts: Map.new(counts, fn {b, c} -> {b, c} end)}

  # A checked before B, thresholds 10 and 5: an A horse with B = 8 proves
  # A comes first (B would have fired otherwise).
  defp ab_data do
    [
      horse("A", %{"A" => {12, 12}, "B" => {8, 8}}),
      horse("A", %{"A" => {10, 10}, "B" => {2, 2}}),
      horse("B", %{"A" => {4, 4}, "B" => {5, 5}}),
      horse("B", %{"A" => {9, 9}, "B" => {7, 7}})
    ]
  end

  test "finds the forced order and the threshold ranges" do
    {orders, true} = BreedOrder.feasible_orders(ab_data(), 20)
    assert orders == [[{"A", 10, 10}, {"B", 1, 5}]]
    assert %{forced_before: [{"A", "B"}]} = BreedOrder.summarize(orders)
  end

  test "unknown positions widen what a horse allows" do
    # The B horse's A count is 9 known + 2 unknown: it may reach 11, but only
    # its known 9 must stay below A's threshold.
    data = [
      horse("A", %{"A" => {10, 10}, "B" => {0, 0}}),
      horse("B", %{"A" => {9, 11}, "B" => {5, 5}})
    ]

    {orders, true} = BreedOrder.feasible_orders(data, 20)
    assert [{"A", 10, 10}, {"B", 1, 5}] in orders
  end

  test "a breed is certain only when every order and threshold agrees" do
    {orders, _} = BreedOrder.feasible_orders(ab_data(), 20)
    assert BreedOrder.certain_breed(orders, %{"A" => 10, "B" => 0}) == "A"
    assert BreedOrder.certain_breed(orders, %{"A" => 3, "B" => 5}) == "B"
    # B = 3 fires only if B's threshold is 3 or less: not certain.
    assert BreedOrder.certain_breed(orders, %{"A" => 3, "B" => 3}) == nil
    assert BreedOrder.likely_breed(orders, %{"A" => 3, "B" => 3}) == "B"
  end

  test "mid_breed: first breed at or above the middle of its range" do
    order = [{"Statehelm", 15, 18}, {"Standardbred", 12, 12}]
    assert BreedOrder.mid_breed(order, %{"Statehelm" => 17, "Standardbred" => 14}) == "Statehelm"

    assert BreedOrder.mid_breed(order, %{"Statehelm" => 16, "Standardbred" => 14}) ==
             "Standardbred"

    assert BreedOrder.mid_breed(order, %{"Statehelm" => 0, "Standardbred" => 11}) == nil
  end
end

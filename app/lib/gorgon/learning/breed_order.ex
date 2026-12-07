defmodule Gorgon.Learning.BreedOrder do
  @moduledoc """
  Infers the breed rule from labelled horses: breeds are checked in a
  priority order, and the first whose switch chromosome has at least its
  threshold of dominant-expressing positions wins.

  Input: labelled horses `%{label: breed, counts: %{breed => {lo, hi}}}`,
  where `lo` counts known dominant-expressing positions and `hi` adds the
  unknown ones (so a partial genome constrains as little as it must).

  For an order, breed `b` needs a threshold `t` with

    * every horse labelled `b`: `hi >= t` (it can reach `b`), and
    * every horse labelled a breed checked after `b`: `lo < t` (it must not
      stop at `b`).

  Horses labelled earlier breeds put no constraint on `b`. So `t` lies in
  `(max lo of later-labelled horses, min hi of b-labelled horses]`. An order
  is feasible when every breed's range is non-empty. Only breeds that label
  at least one horse are ordered; nothing can be said about the others.
  """

  @max_orders 50_000

  @doc """
  Every feasible order, each as `[{breed, lo_threshold, hi_threshold}]`,
  found by depth-first search (pruned as soon as a breed has no threshold).
  Returns `{orders, complete?}`; the search stops after #{@max_orders}.
  """
  def feasible_orders(horses, max_threshold) do
    breeds = horses |> Enum.map(& &1.label) |> Enum.uniq() |> Enum.sort()
    {orders, count} = search(breeds, [], horses, max_threshold, {[], 0})
    {Enum.reverse(orders), count < @max_orders}
  end

  defp search([], placed, _horses, _max, {acc, n}), do: {[Enum.reverse(placed) | acc], n + 1}

  defp search(_remaining, _placed, _horses, _max, {_, n} = acc) when n >= @max_orders, do: acc

  defp search(remaining, placed, horses, max, acc) do
    Enum.reduce(remaining, acc, fn b, acc ->
      later = List.delete(remaining, b)

      case threshold_range(b, later, horses, max) do
        nil -> acc
        {lo, hi} -> search(later, [{b, lo, hi} | placed], horses, max, acc)
      end
    end)
  end

  @doc "Threshold range for `b` when `later` breeds are checked after it, or nil."
  def threshold_range(b, later, horses, max) do
    own = for h <- horses, h.label == b, do: elem(h.counts[b], 1)
    others = for h <- horses, h.label in later, do: elem(h.counts[b], 0)

    lo = Enum.max([0 | others]) + 1
    hi = Enum.min([max | own])
    if lo <= hi, do: {lo, hi}, else: nil
  end

  @doc """
  Summary over feasible orders: for each breed, the positions it can take
  and its overall threshold range; and every pair `{a, b}` where `a` is
  checked before `b` in all feasible orders.
  """
  def summarize(orders) do
    breeds = orders |> List.first([]) |> Enum.map(&elem(&1, 0)) |> Enum.sort()

    per_breed =
      Map.new(breeds, fn b ->
        entries =
          for order <- orders,
              {{^b, lo, hi}, pos} <- Enum.with_index(order, 1),
              do: {pos, lo, hi}

        {b,
         %{
           positions: entries |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort(),
           threshold:
             {Enum.min(Enum.map(entries, &elem(&1, 1))),
              Enum.max(Enum.map(entries, &elem(&1, 2)))}
         }}
      end)

    forced =
      for a <- breeds,
          b <- breeds,
          a != b,
          Enum.all?(orders, fn order -> index(order, a) < index(order, b) end),
          do: {a, b}

    %{orders: length(orders), breeds: per_breed, forced_before: forced}
  end

  defp index(order, b), do: Enum.find_index(order, &(elem(&1, 0) == b))

  @doc """
  The breed a genome's switch counts certainly give under every feasible
  order and every threshold in range, or nil when the orders disagree (or
  none fires for sure). `counts` is `%{breed => count}` from a full genome.

  Under one order, `b` certainly wins when `count >= hi` for `b` and
  `count < lo` for every breed before it.
  """
  def certain_breed([], _counts), do: nil

  def certain_breed(orders, counts) do
    winners =
      orders
      |> Enum.map(fn order -> certain_winner(order, counts) end)
      |> Enum.uniq()

    case winners do
      [b] when is_binary(b) -> b
      _ -> nil
    end
  end

  @doc """
  The breed most feasible orders give with each threshold at the middle of
  its range (ties go to the order listed first), or nil if none fires.
  """
  def likely_breed(orders, counts) do
    orders
    |> Enum.map(fn order ->
      Enum.find_value(order, fn {b, lo, hi} ->
        if Map.fetch!(counts, b) >= (lo + hi) / 2, do: b
      end)
    end)
    |> Enum.reject(&is_nil/1)
    |> case do
      [] ->
        nil

      winners ->
        freq = Enum.frequencies(winners)
        # Stable: the first breed (in order of appearance) with the top count.
        top = freq |> Map.values() |> Enum.max()
        Enum.find(winners, &(freq[&1] == top))
    end
  end

  @doc """
  The breed one order gives with each threshold at the middle of its range
  (fires at a count >= the middle), or nil if none fires.
  """
  def mid_breed(order, counts) do
    Enum.find_value(order, fn {b, lo, hi} ->
      if Map.fetch!(counts, b) >= (lo + hi) / 2, do: b
    end)
  end

  defp certain_winner(order, counts) do
    Enum.reduce_while(order, nil, fn {b, lo, hi}, _ ->
      c = Map.fetch!(counts, b)

      cond do
        c >= hi -> {:halt, b}
        c < lo -> {:cont, nil}
        true -> {:halt, :unsure}
      end
    end)
  end
end

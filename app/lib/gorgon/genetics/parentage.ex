defmodule Gorgon.Genetics.Parentage do
  @moduledoc """
  Parent-pair checks. A foal state is possible when each parent could have
  passed the needed allele: D needs D from both, R needs R from both, x needs
  D from one and R from the other. A mixed parent can pass either; unknown
  (`?`) in any of the three never conflicts.

  On Nick's data a zero-conflict pair identifies the parents uniquely
  (verified for 220, 221, 223, 224, 225, 226).
  """

  def possible?(child, sire, dam) when ?? in [child, sire, dam], do: true
  def possible?(?D, sire, dam), do: gives?(sire, ?D) and gives?(dam, ?D)
  def possible?(?R, sire, dam), do: gives?(sire, ?R) and gives?(dam, ?R)

  def possible?(?x, sire, dam),
    do: (gives?(sire, ?D) and gives?(dam, ?R)) or (gives?(sire, ?R) and gives?(dam, ?D))

  defp gives?(?x, _allele), do: true
  defp gives?(state, allele), do: state == allele

  @doc "Global indices where `child` can't come from `sire` x `dam`."
  def conflicts(child, sire, dam) do
    for {{c, s, d}, i} <- Enum.with_index(zip3(child, sire, dam)), not possible?(c, s, d), do: i
  end

  def conflict_count(child, sire, dam), do: length(conflicts(child, sire, dam))

  @doc """
  Zero-conflict `{sire_id, dam_id}` pairs for `child`. `sires` and `dams` are
  `{id, states}` lists; the child itself is excluded.
  """
  def suggest({child_id, child}, sires, dams) do
    for {sid, s} <- sires,
        {did, d} <- dams,
        child_id not in [sid, did],
        conflict_count(child, s, d) == 0,
        do: {sid, did}
  end

  defp zip3(a, b, c),
    do: Enum.zip([:binary.bin_to_list(a), :binary.bin_to_list(b), :binary.bin_to_list(c)])
end

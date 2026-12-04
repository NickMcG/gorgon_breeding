defmodule Gorgon.Learning.TraitFinder do
  @moduledoc """
  Trait pattern finder (species-generic): which gene patterns could explain
  a trait, given trials where it was present or absent.

  A trial is `%{horse: name, present: boolean, states: binary,
  blocks: %{block_name => [index]}}`; the blocks (from the species profile)
  are the only positions the trait can depend on for that individual.

  Candidate rules:

    * `{:single, i, cond}` - position `i` meets `cond`
    * `{:pair, {i, c1}, {j, c2}}` - both hold
    * `{:count, block, cond, k}` - at least `k` positions of `block` meet `cond`

  where `cond` is `:expressed` (D, or x when mixed expresses dominant) or
  `:recessive` (R). A rule is evaluated on a trial only when all its
  positions (or its block) belong to that trial's blocks, giving `:yes`,
  `:no` or `:unknown` (unknown positions could go either way). A failure
  removes every rule it certainly satisfies; a success removes every rule it
  certainly fails. Unknowns never remove anything.
  """

  @conds [:expressed, :recessive]

  @doc """
  Runs the finder. Options: `:mixed_expresses_dominant` (true), `:pairs`
  (true). Returns surviving candidates and how they were tested.
  """
  def run(trials, opts \\ []) do
    mixed_dom = Keyword.get(opts, :mixed_expresses_dominant, true)
    trials = Enum.map(trials, &Map.put(&1, :pos_set, MapSet.new(positions(&1.blocks))))
    contexts = trials |> Enum.map(& &1.blocks) |> Enum.uniq()

    singles =
      for i <- contexts |> Enum.flat_map(&positions/1) |> Enum.uniq() |> Enum.sort(),
          c <- @conds,
          do: {:single, i, c}

    pairs =
      if Keyword.get(opts, :pairs, true) do
        contexts
        |> Enum.flat_map(fn ctx ->
          ps = ctx |> positions() |> Enum.sort()
          for i <- ps, j <- ps, i < j, c1 <- @conds, c2 <- @conds, do: {:pair, {i, c1}, {j, c2}}
        end)
        |> Enum.uniq()
      else
        []
      end

    counts =
      for {block, ps} <- contexts |> Enum.flat_map(&Map.to_list/1) |> Enum.uniq(),
          c <- @conds,
          k <- 1..length(ps),
          do: {:count, block, c, k}

    judged = fn rule -> judge(rule, trials, mixed_dom) end

    %{
      trials: length(trials),
      successes: Enum.count(trials, & &1.present),
      singles: singles |> Enum.map(judged) |> Enum.filter(& &1.alive),
      pairs: pairs |> Enum.map(judged) |> Enum.filter(& &1.alive),
      counts: counts |> Enum.map(judged) |> Enum.filter(& &1.alive),
      candidates: length(singles) + length(pairs) + length(counts)
    }
  end

  defp positions(blocks), do: blocks |> Map.values() |> List.flatten()

  # Survival and how many trials decided the rule (yes/no) or could not.
  defp judge(rule, trials, mixed_dom) do
    verdicts =
      for t <- trials, applies?(rule, t), do: {t.present, eval(rule, t, mixed_dom)}

    alive =
      not Enum.any?(verdicts, fn
        {false, :yes} -> true
        {true, :no} -> true
        _ -> false
      end)

    %{
      rule: rule,
      alive: alive,
      decided: Enum.count(verdicts, fn {_, v} -> v != :unknown end),
      unknown: Enum.count(verdicts, fn {_, v} -> v == :unknown end)
    }
  end

  defp applies?({:single, i, _}, t), do: MapSet.member?(t.pos_set, i)

  defp applies?({:pair, {i, _}, {j, _}}, t),
    do: MapSet.member?(t.pos_set, i) and MapSet.member?(t.pos_set, j)

  defp applies?({:count, block, _, _}, t), do: Map.has_key?(t.blocks, block)

  @doc "`:yes`, `:no` or `:unknown` for a rule on one trial."
  def eval({:single, i, c}, t, mixed_dom), do: meets(:binary.at(t.states, i), c, mixed_dom)

  def eval({:pair, {i, c1}, {j, c2}}, t, mixed_dom) do
    case {meets(:binary.at(t.states, i), c1, mixed_dom),
          meets(:binary.at(t.states, j), c2, mixed_dom)} do
      {:yes, :yes} -> :yes
      {:no, _} -> :no
      {_, :no} -> :no
      _ -> :unknown
    end
  end

  def eval({:count, block, c, k}, t, mixed_dom) do
    vs = for i <- t.blocks[block], do: meets(:binary.at(t.states, i), c, mixed_dom)
    yes = Enum.count(vs, &(&1 == :yes))
    unknown = Enum.count(vs, &(&1 == :unknown))

    cond do
      yes >= k -> :yes
      yes + unknown < k -> :no
      true -> :unknown
    end
  end

  @doc "Whether a state meets a condition."
  def meets(??, _c, _mixed_dom), do: :unknown
  def meets(?D, :expressed, _), do: :yes
  def meets(?x, :expressed, mixed_dom), do: if(mixed_dom, do: :yes, else: :no)
  def meets(?R, :expressed, _), do: :no
  def meets(?R, :recessive, _), do: :yes
  def meets(?x, :recessive, mixed_dom), do: if(mixed_dom, do: :no, else: :yes)
  def meets(?D, :recessive, _), do: :no

  @doc """
  For each surviving count rule family `{block, cond}`, `{smallest k still
  possible, block size}` (a switch-like trait would need at least k).
  Survivors always run up to the block size: a failure with fewer can't
  rule out more.
  """
  def count_floors(survivors) do
    survivors
    |> Enum.group_by(fn %{rule: {:count, b, c, _}} -> {b, c} end)
    |> Map.new(fn {key, rs} ->
      ks = Enum.map(rs, fn %{rule: {_, _, _, k}} -> k end)
      {key, {Enum.min(ks), Enum.max(ks)}}
    end)
  end

  @doc """
  Which individuals carry the allele a condition needs at position `i`:
  `:expressed` needs a dominant allele (D or x); `:recessive` needs a
  recessive allele (R or x), from both parents.
  """
  def carriers(i, cond, individuals) do
    want = if cond == :expressed, do: [?D, ?x], else: [?R, ?x]
    for {name, states} <- individuals, :binary.at(states, i) in want, do: name
  end
end

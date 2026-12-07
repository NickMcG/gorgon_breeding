defmodule Mix.Tasks.Gorgon.Traits do
  @shortdoc "Trait pattern finder: which gene patterns could explain a trait"
  @moduledoc """
      mix gorgon.traits headgear|horn|antler [--breed NAME] [--no-pairs]

  `headgear` is any horn or antler: each horse's own breed block decides,
  so a horned horse of one breed and an antlered horse of another both
  count as successes.

  Tests candidate rules (one position, two positions together, or at least
  k positions of a block) against every recorded trial of the trait. A
  failure rules out every rule its genome satisfies; a success rules out
  every rule it fails. Unknown positions never rule anything out.

  Prints the single-position rules still possible, grouped by block, with
  the active horses carrying the needed allele (a recessive rule needs that
  allele from both parents, so both sexes are shown). `--breed` limits the
  output to CR 8 and that breed's block (the blocks that would matter for a
  foal of that breed). Trials come from horn_combos.csv and the `horns`
  column of horse_stats.csv.
  """
  use Mix.Task

  require Logger

  alias Gorgon.Genetics.Layout
  alias Gorgon.Learning
  alias Gorgon.Learning.TraitFinder
  alias Gorgon.Species.Horse

  @impl true
  def run(args) do
    {opts, rest, _} = OptionParser.parse(args, strict: [breed: :string, pairs: :boolean])

    trait =
      case rest do
        [t] when t in ["headgear", "horn", "antler"] ->
          t

        _ ->
          Mix.raise("usage: mix gorgon.traits headgear|horn|antler [--breed NAME] [--no-pairs]")
      end

    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    r = Learning.find_trait(trait, pairs: Keyword.get(opts, :pairs, true))
    layout = Horse.layout()
    breed = opts[:breed]
    blocks = Horse.trait_blocks(trait, breed)
    shown = if breed, do: MapSet.new(blocks |> Map.values() |> List.flatten()), else: nil
    info = fn msg -> Mix.shell().info(msg) end

    info.(
      "#{trait}: #{r.trials} horses with trials (#{r.successes} with the trait), " <>
        "#{r.candidates} candidate rules tested"
    )

    if r.conflicts != [],
      do: info.("  contradicting trials, left out: #{Enum.join(r.conflicts, ", ")}")

    info.(
      "Still possible: #{length(r.singles)} single-position, #{length(r.pairs)} two-position, " <>
        "#{length(r.counts)} at-least-k rules"
    )

    if r.successes == 0,
      do: info.("(No success yet: failures can only narrow the field, not confirm a rule.)")

    info.("")
    info.("Single-position rules still possible#{if breed, do: " (#{breed} foal)", else: ""}:")

    r.singles
    |> Enum.filter(fn %{rule: {:single, i, _}} -> is_nil(shown) or MapSet.member?(shown, i) end)
    |> Enum.group_by(fn %{rule: {:single, i, _}} -> elem(Layout.locate(layout, i), 0) end)
    |> Enum.sort()
    |> Enum.each(fn {chromosome, rules} ->
      info.("  CR #{chromosome}:")

      for %{rule: {:single, i, c}} = s <- Enum.sort_by(rules, fn %{rule: {_, i, _}} -> i end) do
        need = if c == :expressed, do: "D or x", else: "R"

        tested =
          "#{s.decided} trials#{if s.unknown > 0, do: " (+#{s.unknown} unknown)", else: ""}"

        info.(
          "    #{Layout.coord_of_index(layout, i)} #{String.pad_trailing(need, 6)} #{String.pad_trailing(tested, 22)} " <>
            carriers(s.carriers, c)
        )
      end
    end)

    info.("")

    info.(
      "At-least-k rules (a switch-like trait would need at least k positions; k still possible):"
    )

    for {{block, c}, {lo, hi}} <- Enum.sort(TraitFinder.count_floors(r.counts)),
        is_nil(breed) or Map.has_key?(blocks, block) do
      size = if breed, do: " of #{length(blocks[block])}", else: ""
      k = if lo == hi, do: "k = #{lo}", else: "k #{lo}-#{hi}"
      info.("  #{String.pad_trailing(block, 18)} #{c}: #{k}#{size}")
    end
  end

  defp carriers([], _), do: "no carrier in the stable: needs an outside horse"

  defp carriers(cs, cond) do
    males = for {n, "male"} <- cs, do: short(n)
    females = for {n, "female"} <- cs, do: short(n)

    note =
      if cond == :recessive and (males == [] or females == []), do: "  [one sex only]", else: ""

    "carriers M: #{list(males)} | F: #{list(females)}#{note}"
  end

  defp list([]), do: "-"
  defp list(ns), do: Enum.join(ns, ", ")

  defp short("Baby Horse " <> n), do: n
  defp short("Wild Horse " <> n), do: n
  defp short(n), do: n
end

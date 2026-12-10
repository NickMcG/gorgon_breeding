defmodule Gorgon.Engine.Hunt do
  @moduledoc """
  Gene hunting (species-generic): is an uncaptured wild horse worth a stable
  slot? The candidate is judged as if it joined the active horses, with the
  same measures as `Gorgon.Engine.Stable`:

    * `missing`: wanted alleles (target stat positions and the breed switch)
      it carries that no active horse carries
    * `rare`: wanted alleles it carries that only one active horse carries,
      or that no active horse of its sex carries
    * `headgear`: headgear candidate positions it carries (unverified rules)
    * `gain`: how much the round value rises with it (its `loss` in
      `Stable.evaluate/4`), and its best mating `{value, partner}`
    * `replaces`: when no slot is free, the horse that would be released to
      make room (smallest loss, never the last carrier of a wanted allele or
      headgear candidate), or `:itself` when the candidate is the weakest

  With the sex unknown, it is judged both ways (`by_sex`) and the verdict
  takes the better one. Unknown states (`?`) never count as carrying; wanted
  alleles nobody carries where the candidate shows `?` are listed as
  `unknown_missing`.

  Verdict (Nick, 2026-12-09): `:capture` when it brings a missing allele,
  carries the first headgear candidate (08B2 for horses), or gains at least
  `:capture_gain`; else `:maybe` when it carries a rare allele or another
  headgear candidate; else `:skip`.
  """

  alias Gorgon.Engine.{Stable, Target}

  @name "(candidate)"

  @doc """
  `horses`: active horses as for `Stable.evaluate/4`. `cand`: `%{states,
  sex}` (sex nil when unknown). Options: `:mares`, `:headgear` (`[{index,
  want}]`, the first is the strong one), `:missing` (positions no active horse
  carries), `:free_slots`, `:capture_gain` (default 5.0).
  """
  def evaluate(ctx, target, horses, cand, opts \\ []) do
    headgear = opts[:headgear] || []
    sexes = if cand.sex in ["male", "female"], do: [cand.sex], else: ["male", "female"]

    by_sex =
      Map.new(sexes, fn sex ->
        {sex, as_sex(ctx, target, horses, %{cand | sex: sex}, headgear, opts)}
      end)

    best_sex = Enum.max_by(sexes, &by_sex[&1].gain)
    pick = by_sex[best_sex]

    hg =
      for {{i, want}, n} <- Enum.with_index(headgear),
          c = :binary.at(cand.states, i),
          Target.carries?(want, c) or c == ??,
          do: %{
            index: i,
            want: want,
            strong: n == 0,
            state: if(c == ??, do: :unknown, else: :carries)
          }

    unknown_missing =
      for i <- opts[:missing] || [], :binary.at(cand.states, i) == ??, do: {i, target.want[i]}

    verdict =
      cond do
        pick.missing != [] -> :capture
        Enum.any?(hg, &(&1.strong and &1.state == :carries)) -> :capture
        pick.gain >= (opts[:capture_gain] || 5.0) -> :capture
        Enum.any?(Map.values(by_sex), &(&1.rare != [])) -> :maybe
        Enum.any?(hg, &(&1.state == :carries)) -> :maybe
        true -> :skip
      end

    %{
      by_sex: by_sex,
      sex: best_sex,
      gain: pick.gain,
      best: pick.best,
      missing: pick.missing,
      rare: by_sex |> Map.values() |> Enum.flat_map(& &1.rare) |> Enum.uniq(),
      headgear: hg,
      unknown_missing: unknown_missing,
      replaces: pick.replaces,
      verdict: verdict,
      reason: reason(verdict, pick, hg, by_sex, opts[:capture_gain] || 5.0)
    }
  end

  defp as_sex(ctx, target, horses, cand, headgear, opts) do
    me = Map.merge(cand, %{name: @name, score: nil})
    all = horses ++ [me]
    eval = Stable.evaluate(ctx, target, all, mares: opts[:mares], headgear: headgear)
    row = Enum.find(eval.rows, &(&1.name == @name))

    carriers =
      for i <- target.stat_positions ++ target.switch.positions,
          want = target.want[i],
          Target.carries?(want, :binary.at(cand.states, i)),
          into: %{},
          do: {i, for(h <- horses, Target.carries?(want, :binary.at(h.states, i)), do: h)}

    one_carrier =
      for {i, [h]} <- carriers, do: %{index: i, want: target.want[i], why: {:one_carrier, h.name}}

    no_same_sex =
      for {i, [_ | _] = hs} <- carriers,
          Enum.all?(hs, &(&1.sex != cand.sex)),
          length(hs) > 1,
          do: %{index: i, want: target.want[i], why: {:no_carrier_of_sex, cand.sex}}

    replaces =
      if (opts[:free_slots] || 1) <= 0 do
        case Stable.release(ctx, target, all, 1, mares: opts[:mares], headgear: headgear).picks do
          [%{name: @name}] -> :itself
          [%{name: name, loss: loss}] -> {name, loss}
          [] -> nil
        end
      end

    %{
      gain: row.loss,
      best: row.best,
      missing: row.unique,
      rare: Enum.sort_by(one_carrier ++ no_same_sex, & &1.index),
      replaces: replaces
    }
  end

  defp reason(:capture, pick, hg, _by_sex, gain) do
    cond do
      pick.missing != [] ->
        "brings #{plural(length(pick.missing), "wanted allele")} no stable horse carries"

      Enum.any?(hg, &(&1.strong and &1.state == :carries)) ->
        "carries the main headgear candidate"

      true ->
        "raises the round value by #{Float.round(pick.gain, 1)} (>= #{gain})"
    end
  end

  defp reason(:maybe, _pick, hg, by_sex, _gain) do
    rare = by_sex |> Map.values() |> Enum.flat_map(& &1.rare) |> Enum.uniq_by(& &1.index)

    if rare != [],
      do: "carries #{plural(length(rare), "rare wanted allele")}",
      else: "carries #{plural(Enum.count(hg, &(&1.state == :carries)), "headgear candidate")}"
  end

  defp reason(:skip, _pick, _hg, _by_sex, _gain), do: "nothing the stable lacks"

  defp plural(1, word), do: "1 #{word}"
  defp plural(n, word), do: "#{n} #{word}s"
end

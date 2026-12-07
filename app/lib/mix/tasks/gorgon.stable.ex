defmodule Mix.Tasks.Gorgon.Stable do
  @shortdoc "What each horse is worth to the program, and whom to release"
  @moduledoc """
      mix gorgon.stable [--free N [--allow-allele-loss]] [--mares K] [--breed NAME]

  One row per active horse:

    * score: its own score (only when it shows the target breed)
    * best mating: estimated value of its best next foal, and the partner
    * loss: how much the round value (the K best mares' best matings, default
      K from config `stable_mares_per_round`) drops without it
    * unique: wanted alleles no other active horse carries (listed below the
      table with the stat they serve); last of sex: wanted alleles no other
      horse of its sex carries
    * headgear: carried headgear candidates (config `headgear_candidates`,
      unverified hypotheses); `*` = the only carrier
    * verdict: `keep` (loss > 0), `check alleles` (loss 0 but the only
      carrier of a wanted allele or headgear candidate: weigh them),
      `candidate` (loss 0, nothing unique)

  `--free N` suggests N horses to release: one at a time, the smallest loss
  first, never the last carrier of a wanted allele or headgear candidate unless
  `--allow-allele-loss`. Wild and bred horses are judged the same way.
  """
  use Mix.Task

  require Logger

  alias Gorgon.Engine
  alias Gorgon.Genetics.{GeneTable, Layout}

  @profile Gorgon.Species.Horse

  @impl true
  def run(args) do
    {opts, _, invalid} =
      OptionParser.parse(args,
        strict: [free: :integer, allow_allele_loss: :boolean, mares: :integer, breed: :string]
      )

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    case Engine.stable(
           breed: opts[:breed],
           mares: opts[:mares],
           release: opts[:free],
           allow_allele_loss: opts[:allow_allele_loss]
         ) do
      {:ok, r} -> print(r)
      {:error, e} -> Mix.raise("cannot evaluate: #{inspect(e)}")
    end
  end

  defp info(msg), do: Mix.shell().info(msg)

  defp print(r) do
    layout = @profile.layout()
    effects = GeneTable.effects(@profile)
    t = r.target

    info(
      "Stable for a #{t.breed} (model: #{r.model.version}); #{length(r.rows)} horses, " <>
        "#{r.slots} free slots"
    )

    info(
      "Round value (the #{r.mares} best mares' best matings, estimated): #{round(r.round_value)}"
    )

    info("")

    info(
      "  horse          sex  breed          score  best mating          loss  unique  last of sex  headgear          verdict"
    )

    r.rows
    |> Enum.sort_by(&{verdict_rank(&1.verdict), -&1.loss, -elem(&1.best, 0)})
    |> Enum.each(fn h ->
      {bv, partner} = h.best

      info(
        "  #{pad(short(h.name), 14)} #{pad(sex(h.sex), 3)}  " <>
          "#{pad(h.breed || "?", 13)} #{lpad(h.score && round(h.score), 5)}  " <>
          "#{lpad(round(bv), 4)} x #{pad(short(partner), 13)} #{lpad(round(h.loss), 5)}  " <>
          "#{lpad(length(h.unique), 6)}  #{lpad(length(h.sex_unique), 11)}  " <>
          "#{pad(headgear(layout, h.headgear), 17)} #{verdict(h.verdict)}"
      )
    end)

    info("")
    info("Unique wanted alleles (no other active horse carries them), by the stat they serve:")

    with_unique = Enum.filter(r.rows, &(&1.unique != []))
    if with_unique == [], do: info("  none")

    for h <- Enum.sort_by(with_unique, &(-length(&1.unique))) do
      info("  #{pad(short(h.name), 21)} #{alleles(layout, effects, t, h.unique)}")
    end

    if r.release, do: print_release(r, layout, effects)

    info("")

    info(
      "Estimates use the fast estimate; loss counts only the next round. A horse outside the " <>
        "#{r.mares} best mares, or nobody's best stallion, shows loss 0 but may still be a backup."
    )
  end

  defp print_release(r, layout, effects) do
    rel = r.release
    info("")
    info("Suggested releases (one at a time, smallest loss first):")

    for p <- rel.picks do
      lost =
        [
          p.unique != [] && "loses #{alleles(layout, effects, r.target, p.unique)}",
          p.headgear != [] &&
            "loses headgear candidate #{Enum.map_join(p.headgear, " ", &Layout.coord_of_index(layout, &1))}"
        ]
        |> Enum.filter(& &1)
        |> Enum.map_join("", &("  " <> &1))

      rec = r.stats_status[p.name] || %{}

      reminder =
        if rec[:height] && rec[:coat],
          do: "",
          else: "  (record height and visuals in horse_stats.csv first)"

      info("  #{pad(short(p.name), 21)} loss #{lpad(round(p.loss), 4)}#{lost}#{reminder}")
    end

    info("  round value after: #{round(rel.round_value_after)} (now #{round(r.round_value)})")

    if rel.short > 0 do
      info(
        "  #{rel.short} more would each lose a wanted allele or headgear candidate nobody else carries; " <>
          "--allow-allele-loss to include them"
      )
    end
  end

  # Coordinates with the wanted state, grouped by stat (e.g. "To: 03B4R 10B1D").
  defp alleles(layout, effects, t, list) do
    list
    |> Enum.group_by(fn {i, want} -> stat_of(effects, i, want) end, fn {i, want} ->
      Layout.coord_of_index(layout, i) <> if(want == :recessive, do: "R", else: "D")
    end)
    |> Enum.sort()
    |> Enum.map_join("; ", fn {stat, cs} -> "#{stat_abbrev(stat, t)}: #{Enum.join(cs, " ")}" end)
  end

  # The stat the wanted state adds to, else the one it avoids taking away
  # from; :switch for the breed switch (no stat effect).
  defp stat_of(effects, i, want) do
    {dom, rec} = elem(effects, i)

    case {Gorgon.Engine.Target.effect_of(effects, i, want), dom, rec} do
      {{stat, _}, _, _} -> stat
      {nil, {stat, _}, _} -> stat
      {nil, nil, {stat, _}} -> stat
      _ -> :switch
    end
  end

  defp stat_abbrev(:switch, t), do: "#{t.breed} switch"
  defp stat_abbrev(stat, _), do: stat |> to_string() |> String.capitalize()

  defp headgear(_layout, []), do: "-"

  defp headgear(layout, hg) do
    Enum.map_join(hg, " ", fn {i, sole} ->
      Layout.coord_of_index(layout, i) <> if(sole, do: "*", else: "")
    end)
  end

  defp verdict_rank(:keep), do: 0
  defp verdict_rank(:check_alleles), do: 1
  defp verdict_rank(:candidate), do: 2

  defp verdict(:keep), do: "keep"
  defp verdict(:check_alleles), do: "check alleles"
  defp verdict(:candidate), do: "candidate"

  defp sex("male"), do: "M"
  defp sex("female"), do: "F"
  defp sex(_), do: "?"

  defp short("Baby Horse " <> n), do: n
  defp short("Wild Horse " <> n), do: n
  defp short(nil), do: "-"
  defp short(n), do: n

  defp pad(x, n), do: String.pad_trailing(to_string(x), n)
  defp lpad(nil, n), do: String.pad_leading("-", n)
  defp lpad(x, n), do: String.pad_leading(to_string(x), n)
end

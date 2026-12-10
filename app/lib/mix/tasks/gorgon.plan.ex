defmodule Mix.Tasks.Gorgon.Plan do
  @shortdoc "Rank every legal pair by the expected next foal"
  @moduledoc """
      mix gorgon.plan [--top N] [--sire NAME ...] [--dam NAME ...]
                      [--samples N] [--seed N] [--breed NAME]
                      [--ahead [--foals N]]

  Ranks every legal pair (active male x active female with genomes; mares
  marked `pregnant` or `pending` in matings.csv are left out; each
  holds a stable slot, as in the game) by the expected score of
  the next foal: the score (six stats capped at 100 + 0.1 x Intelligence) of
  a target-breed foal, 0 for any other breed.

  Columns: expected score; chance of the target breed; mean and 90th
  percentile score of target-breed foals; chance the foal is a colt / filly
  of the target breed that beats the best recorded horse of its sex;
  expected wanted positions the foal shows and has fixed (of the target's
  total, see `mix gorgon.target`); the game's success and male chances.

  `--ahead` looks two generations ahead and ranks by `gain`: how much the
  foal is expected to improve the best mating available next round (each
  simulated foal paired with every stable horse of the other sex; `--foals`
  per pair, default 100). It also suggests this round's matings: one per
  available mare, best first, as many as can start: limited by free stable
  slots and by the game's cap on open matings plus pregnancies (config
  `max_open_matings`).
  """
  use Mix.Task

  require Logger

  @impl true
  def run(args) do
    {opts, _, invalid} =
      OptionParser.parse(args,
        strict: [
          top: :integer,
          sire: :keep,
          dam: :keep,
          samples: :integer,
          seed: :integer,
          breed: :string,
          ahead: :boolean,
          foals: :integer
        ]
      )

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    sires = for {:sire, n} <- opts, do: n
    dams = for {:dam, n} <- opts, do: n

    plan_opts =
      [
        breed: opts[:breed],
        samples: opts[:samples],
        seed: opts[:seed],
        sires: if(sires == [], do: nil, else: sires),
        dams: if(dams == [], do: nil, else: dams),
        ahead: opts[:ahead],
        foals: opts[:foals]
      ]

    case Gorgon.Engine.plan(plan_opts) do
      {:ok, r} -> print(r, opts[:top] || 15)
      {:error, e} -> Mix.raise("cannot plan: #{inspect(e)}")
    end
  end

  defp info(msg), do: Mix.shell().info(msg)

  defp print(r, top) do
    t = r.target
    total = length(t.stat_positions) + length(t.switch.positions)
    best = fn sex -> r.best[sex] end

    info("Pairs for a #{t.breed} (model: #{r.model.version}); #{length(r.pairs)} legal pairs")

    for {sex, label} <- [{"male", "colt"}, {"female", "filly"}] do
      case best.(sex) do
        {score, name} -> info("  best #{label} to beat: #{name} (score #{round(score)})")
        nil -> info("  no recorded #{t.breed} #{label} yet")
      end
    end

    if r.pregnant != [],
      do: info("  pregnant or mating (left out): #{Enum.join(r.pregnant, ", ")}")

    info("  free stable slots for new foals: #{r.slots}")

    info("  open matings and pregnancies: #{r.open_matings} of #{r.max_open_matings} (game cap)")
    info("")

    if r[:round], do: print_ahead(r, top), else: print_table(r, top, total)
  end

  defp print_ahead(r, top) do
    t = r.target

    info(
      "Look-ahead (#{r.foals} simulated foals per pair). Next round, each mare's best mating (estimated):"
    )

    r.mare_best
    |> Enum.sort_by(fn {_, {v, _}} -> -v end)
    |> Enum.with_index(1)
    |> Enum.each(fn {{mare, {v, sire}}, i} ->
      mark = if i <= r.mares_per_round, do: "*", else: " "
      info("  #{mark} #{pad(short(mare), 14)} x #{pad(short(sire), 5)} #{lpad(round(v), 4)}")
    end)

    info(
      "  (* = the #{r.mares_per_round} best mares, one per free slot: round value #{round(r.round_value)})"
    )

    info("")

    info(
      "gain = how much the foal raises that round value (a filly as a new mare, a colt as a better stallion)."
    )

    info("")

    info(
      "Suggested this round (one per mare, best first, up to #{r.starts}: free slots and " <>
        "room under the open-mating cap; " <>
        "sires within the ± noise count as ties, won by the better next foal):"
    )

    if r.round == [] do
      info("  none: no free slot, at the open-mating cap, or no available mare")
    end

    for p <- r.round do
      info(
        "  #{pad(short(p.sire), 5)} x #{pad(short(p.dam), 14)} gain #{lpad(num(p.gain), 3)} ±#{lpad(num(2 * p.gain_se), 2)}  " <>
          "next foal #{lpad(num(p.value), 3)}  P(Sb) #{lpad(pct(p.p_breed), 4)}  #{mating(p.mating)}" <>
          partners(p)
      )
    end

    print_timing(r.round)

    info("")

    info(
      "  sire          dam                     gain  P(gain)  colt/filly gain  value  P(#{abbrev(t.breed)})  mean  success  male  useful foals pair with"
    )

    r.pairs
    |> Enum.take(top)
    |> Enum.each(fn p ->
      g = p.gain_by_sex

      info(
        "  #{pad(short(p.sire), 13)} #{pad(short(p.dam), 22)} #{lpad(num(p.gain), 4)}  #{lpad(pct(p.p_gain), 7)}  " <>
          "#{lpad("#{num(g["male"])} / #{num(g["female"])}", 15)}  #{lpad(round(p.value), 5)}  " <>
          "#{lpad(pct(p.p_breed), 5)}  #{lpad(num(p.mean_score), 4)}  #{mating(p.mating)}" <>
          partners(p)
      )
    end)

    if length(r.pairs) > top, do: info("  ... #{length(r.pairs) - top} more (--top N)")
    info("")

    info(
      "Estimates: next-round values use the fast estimate (checked against simulation: within ~7 points)."
    )
  end

  # Mating and recovery times (unmodified game values): a stallion covers his
  # next mare after mating + recovery; each mare's round adds gestation.
  defp print_timing([]), do: :ok

  defp print_timing(round) do
    mating = Application.get_env(:gorgon, :mating_minutes, 204)
    gestation = Application.get_env(:gorgon, :gestation_minutes, 4320)
    recovery = Application.get_env(:gorgon, :recovery_minutes, 158)

    for {sire, ps} <- Enum.group_by(round, & &1.sire), length(ps) > 1 do
      n = length(ps)

      info(
        "  #{short(sire)} covers #{n} mares one after another: the last mating ends " <>
          "#{duration((n - 1) * (mating + recovery) + mating)} after the first starts"
      )
    end

    info(
      "  each mare: mating #{duration(mating)} + gestation #{duration(gestation)} + recovery " <>
        "#{duration(recovery)} = #{duration(mating + gestation + recovery)} per round"
    )
  end

  defp duration(min) do
    {d, rest} = {div(min, 1440), rem(min, 1440)}
    {h, m} = {div(rest, 60), rem(rest, 60)}

    [{d, "d"}, {h, "h"}, {m, "min"}]
    |> Enum.reject(fn {v, _} -> v == 0 end)
    |> Enum.map_join(" ", fn {v, u} -> "#{v} #{u}" end)
  end

  defp partners(%{partners: []}), do: ""

  defp partners(%{partners: ps}),
    do: "  " <> Enum.map_join(Enum.take(ps, 2), ", ", fn {n, c} -> "#{short(n)} (#{c})" end)

  defp mating(nil), do: "      -     -"

  defp mating(m),
    do: "#{lpad("#{Float.round(m.success, 2)}%", 7)}  #{lpad("#{Float.round(m.male, 1)}%", 5)}"

  defp print_table(r, top, total) do
    t = r.target

    info(
      "  sire          dam                     value  P(#{abbrev(t.breed)})  mean  p90  " <>
        "P(better colt)  P(better filly)  shown/#{total}  fixed  success  male"
    )

    r.pairs
    |> Enum.take(top)
    |> Enum.each(fn p ->
      m = p.mating

      info(
        "  #{pad(short(p.sire), 13)} #{pad(short(p.dam), 22)} #{lpad(round(p.value), 6)}  " <>
          "#{lpad(pct(p.p_breed), 5)}  #{lpad(num(p.mean_score), 4)}  #{lpad(num(p.p90_score), 3)}  " <>
          "#{lpad(pct(p.p_better["male"]), 14)}  #{lpad(pct(p.p_better["female"]), 15)}  " <>
          "#{lpad(round(p.expected.met), 9)}  #{lpad(round(p.expected.fixed), 5)}  " <>
          "#{lpad(m && "#{Float.round(m.success, 2)}%", 7)}  #{lpad(m && "#{Float.round(m.male, 1)}%", 5)}"
      )
    end)

    if length(r.pairs) > top, do: info("  ... #{length(r.pairs) - top} more (--top N)")
    info("")
    info("value = expected score of the next foal (0 if not #{t.breed}); scores out of 610.")

    info(
      "P(better ...) includes the game's male chance and the breed chance; ranges include model error."
    )
  end

  defp short("Baby Horse " <> n), do: n
  defp short("Wild Horse " <> n), do: n
  defp short(n), do: n

  defp abbrev("Standardbred"), do: "Sb"
  defp abbrev(b), do: b

  defp pct(nil), do: "-"
  defp pct(p), do: "#{round(p * 100)}%"

  defp num(nil), do: "-"
  defp num(x), do: "#{round(x)}"

  defp pad(x, n), do: String.pad_trailing(to_string(x), n)
  defp lpad(nil, n), do: String.pad_leading("-", n)
  defp lpad(x, n), do: String.pad_leading(to_string(x), n)
end

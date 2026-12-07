defmodule Mix.Tasks.Gorgon.Plan do
  @shortdoc "Rank every legal pair by the expected next foal"
  @moduledoc """
      mix gorgon.plan [--top N] [--sire NAME ...] [--dam NAME ...]
                      [--samples N] [--seed N] [--breed NAME]

  Ranks every legal pair (active male x active female with genomes; mares
  marked `pregnant` in matings.csv are left out) by the expected score of
  the next foal: the score (six stats capped at 100 + 0.1 x Intelligence) of
  a target-breed foal, 0 for any other breed.

  Columns: expected score; chance of the target breed; mean and 90th
  percentile score of target-breed foals; chance the foal is a colt / filly
  of the target breed that beats the best recorded horse of its sex;
  expected wanted positions the foal shows and has fixed (of the target's
  total, see `mix gorgon.target`); the game's success and male chances.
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
          breed: :string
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
        dams: if(dams == [], do: nil, else: dams)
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

    if r.pregnant != [], do: info("  pregnant (left out): #{Enum.join(r.pregnant, ", ")}")
    info("")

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

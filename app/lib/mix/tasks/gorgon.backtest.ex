defmodule Mix.Tasks.Gorgon.Backtest do
  @shortdoc "Predict every foal with known parents and compare with the game"
  @moduledoc """
      mix gorgon.backtest [--samples N] [--seed N] [--fit ID]

  For each foal with recorded parents: the breed chance given to the real
  breed, whether the guess was right, and each stat's actual value against
  the predicted mean and 10-90% range. `genome` is the model applied to the
  foal's own genome (model error only, no inheritance uncertainty).
  `--fit ID` uses that model fit instead of the active one.
  """
  use Mix.Task

  require Logger

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)

  @impl true
  def run(args) do
    {opts, _, _} =
      OptionParser.parse(args, strict: [samples: :integer, seed: :integer, fit: :integer])

    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    opts =
      case Keyword.pop(opts, :fit) do
        {nil, opts} -> opts
        {id, opts} -> Keyword.put(opts, :fit, Gorgon.Repo.get!(Gorgon.Registry.ModelFit, id))
      end

    rows = Gorgon.Engine.backtest(opts)
    info = fn msg -> Mix.shell().info(msg) end

    for r <- rows do
      o = r.outcome
      info.("#{r.foal} = #{r.sire} x #{r.dam}  (#{r.conflicts} conflicts)")
      info.("  " <> Gorgon.Engine.describe(o))

      for stat <- @stats, s = o["stats"][stat], s["actual"] do
        g = r.from_genome[stat]
        mark = if Map.get(s, "inside"), do: " ", else: "!"
        mean = if s["mean"], do: round(s["mean"]), else: "-"

        info.(
          "  #{mark} #{String.pad_trailing(stat, 13)} actual #{s["actual"]}  pred #{mean}  genome #{g && round(g)}"
        )
      end
    end

    t = Gorgon.Engine.backtest_summary(rows)
    info.("")

    info.(
      "#{t.foals} foals; breed guess right #{t.guess_right}/#{t.foals}; " <>
        "stats inside range #{t.inside}/#{t.compared}; mean abs error #{t.mae}"
    )
  end
end

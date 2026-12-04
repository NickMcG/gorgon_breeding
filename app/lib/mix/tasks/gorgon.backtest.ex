defmodule Mix.Tasks.Gorgon.Backtest do
  @shortdoc "Predict every foal with known parents and compare with the game"
  @moduledoc """
      mix gorgon.backtest [--samples N] [--seed N]

  For each foal with recorded parents: the breed chance given to the real
  breed, whether the guess was right, and each stat's actual value against
  the predicted mean and 10-90% range. `genome` is the model applied to the
  foal's own genome (model error only, no inheritance uncertainty).
  """
  use Mix.Task

  require Logger

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)

  @impl true
  def run(args) do
    {opts, _, _} = OptionParser.parse(args, strict: [samples: :integer, seed: :integer])
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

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

    compared = for r <- rows, {_, s} <- r.outcome["stats"], Map.has_key?(s, "inside"), do: s
    inside = Enum.count(compared, & &1["inside"])

    mae =
      if compared == [],
        do: 0,
        else: Enum.sum(Enum.map(compared, &abs(&1["error"]))) / length(compared)

    info.("")

    info.(
      "#{length(rows)} foals; breed guess right #{Enum.count(rows, & &1.outcome["guess_correct"])}/#{length(rows)}; " <>
        "stats inside range #{inside}/#{length(compared)}; mean abs error #{Float.round(mae * 1.0, 1)}"
    )
  end
end

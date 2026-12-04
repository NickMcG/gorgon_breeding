defmodule Mix.Tasks.Gorgon.Predict do
  @shortdoc "Predict a foal of SIRE x DAM"
  @moduledoc """
      mix gorgon.predict "Baby Horse 197" "Baby Horse 199" [--save] [--samples N] [--seed N]

  Prints the breed odds (exact Standardbred chance plus the simulated split,
  each labelled `rule` or `guess`), each stat's expected value and 10-90%
  range, and the expected number of mixed positions.

  `--save` stores the prediction. When the foal is imported with these
  parents, `mix gorgon.import` compares it with what the game showed.
  """
  use Mix.Task

  require Logger

  @switches [save: :boolean, samples: :integer, seed: :integer]

  @impl true
  def run(args) do
    {opts, positional, invalid} = OptionParser.parse(args, strict: @switches)

    if invalid != [] or length(positional) != 2,
      do: Mix.raise(~s|usage: mix gorgon.predict "SIRE" "DAM" [--save] [--samples N] [--seed N]|)

    Mix.Task.run("app.start")
    Logger.configure(level: :info)
    [sire, dam] = positional

    case Gorgon.Engine.predict(sire, dam, Keyword.take(opts, [:samples, :seed])) do
      {:ok, prediction} ->
        print(prediction)

        for notice <- Gorgon.Learning.pending_notices(),
            do: Mix.shell().info("\n[notice] " <> notice)

        if opts[:save] do
          {:ok, saved} = Gorgon.Engine.save_prediction(prediction)
          Mix.shell().info("\nsaved as prediction ##{saved.id}")
        end

      {:error, reason} ->
        Mix.raise("cannot predict: #{inspect(reason)}")
    end
  end

  defp print(%{sire: sire, dam: dam, result: r}) do
    info = fn msg -> Mix.shell().info(msg) end

    info.(
      "#{sire.name} x #{dam.name}  (model: #{r["model_version"]}, #{r["samples"]} simulated foals, seed #{r["seed"]})"
    )

    case r["mating"] do
      %{"success" => success, "male" => male} ->
        info.(
          "Mating: #{:erlang.float_to_binary(success * 1.0, decimals: 2)}% success, " <>
            "foal #{:erlang.float_to_binary(male * 1.0, decimals: 2)}% male"
        )

      _ ->
        info.("Mating: chance unknown (Virility/Fertility not recorded)")
    end

    info.("")
    info.("Breed")

    for b <- r["breeds"] do
      certain =
        if b["p_rule"] && b["p_rule"] < b["p"],
          do: ", certain #{pct(b["p_rule"])}",
          else: ""

      info.("  #{pad(b["name"], 14)} #{pct(b["p"])}  simulated (#{b["basis"]}#{certain})")
    end

    for {name, p} <- r["exact"],
        do: info.("  (#{name} threshold reached: #{pct(p)}, exact)")

    info.("  guess: #{r["guess"]["name"]} [#{r["guess"]["basis"]}]")
    info.("")
    info.("Stats (mean, 10-90% range incl. model error)")

    for stat <- ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility) do
      s = r["stats"][stat]

      line =
        if s["mean"],
          do: "#{num(s["mean"])}  (#{num(s["p10"])}-#{num(s["p90"])})",
          else: "unknown (no base for this breed yet)"

      unknown =
        if s["unknown"] && s["unknown"] > 0 && s["mean"],
          do: "  [unknown in #{pct(s["unknown"])} of foals]",
          else: ""

      info.("  #{pad(stat, 13)} #{line}#{unknown}")
    end

    info.("")
    info.("Expected mixed positions: #{num(r["expected_mixed"])}")
  end

  defp pad(s, n), do: String.pad_trailing(s, n)
  defp pct(p), do: :erlang.float_to_binary(p * 100.0, decimals: 1) <> "%"
  defp num(v), do: v |> Kernel.*(1.0) |> round() |> Integer.to_string()
end

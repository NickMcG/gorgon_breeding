defmodule Mix.Tasks.Gorgon.Mating do
  @shortdoc "Record a mating result in matings.csv"
  @moduledoc """
      mix gorgon.mating SIRE DAM RESULT [--foal NAME] [--date YYYY-MM-DD]
                        [--success X --male Y] [--notes TEXT] [--at TIME]
                        [--file PATH]

  Records a mating in `../docs/data/matings.csv` and re-imports the mating
  log. RESULT: `pending` (attempt in progress), `pregnant`, `none` (failed),
  `foal` (born; add `--foal NAME` once its genes are imported) or `checked`
  (chances shown, no mating; give `--success` and `--male`).

  Horse names can be short: `197`, `02B1`, `Cl Female` match `Baby Horse
  197`, `Wild Horse Female 02B1`, `Wild Horse Cl Female`.

  If the pair's latest row is still open (`pending` or `pregnant`), the new
  result updates it in place (its date and notes are kept); otherwise a new
  row is added, dated today unless `--date`.

  `--at` is when the mating started, local time (`14:05` for today, or
  `2026-12-08 14:05`); the overlay's countdowns use it. A new `pending` row
  without `--at` is stamped with the current time.

      mix gorgon.mating 226 221 pregnant
      mix gorgon.mating 197 199 foal --foal "Baby Horse 227"
  """
  use Mix.Task

  require Logger

  alias Gorgon.Importer.{MatingLog, Matings, Report}
  alias Gorgon.Registry
  alias Gorgon.Registry.Mating

  @impl true
  def run(args) do
    {opts, argv, invalid} =
      OptionParser.parse(args,
        strict: [
          foal: :string,
          date: :string,
          success: :float,
          male: :float,
          notes: :string,
          at: :string,
          file: :string
        ]
      )

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")

    [sire, dam, result] =
      case argv do
        [_, _, _] = a -> a
        _ -> Mix.raise("usage: mix gorgon.mating SIRE DAM RESULT (see mix help gorgon.mating)")
      end

    if result not in Mating.results(),
      do: Mix.raise("RESULT must be one of #{Enum.join(Mating.results(), ", ")}")

    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    path = opts[:file] || Path.expand("../docs/data/matings.csv", File.cwd!())

    attrs = %{
      sire: resolve(sire, "male"),
      dam: resolve(dam, "female"),
      result: result,
      foal: opts[:foal] && resolve(opts[:foal], nil),
      date: opts[:date] && Date.from_iso8601!(opts[:date]),
      success_chance: opts[:success],
      male_chance: opts[:male],
      notes: opts[:notes],
      started_at: opts[:at] && parse_at(opts[:at])
    }

    {how, row} = MatingLog.record(path, attrs)

    Mix.shell().info(
      "#{how} #{Path.basename(path)}: " <>
        Gorgon.Importer.CsvFile.encode(
          ~w(date sire dam result success_chance male_chance foal notes started_at),
          row
        )
    )

    report = Matings.import_file(path, Report.new())
    for {level, msg} <- Report.messages(report), do: Mix.shell().info("[#{level}] #{msg}")
    if Report.messages(report, :error) != [], do: exit({:shutdown, 1})
  end

  defp parse_at(text) do
    text =
      if String.match?(text, ~r/^\d{1,2}:\d{2}$/),
        do:
          "#{NaiveDateTime.to_date(NaiveDateTime.local_now())} #{String.pad_leading(text, 5, "0")}",
        else: text

    case Matings.started_at(text) do
      {:ok, t} -> t
      _ -> Mix.raise("--at: use HH:MM or YYYY-MM-DD HH:MM, got #{inspect(text)}")
    end
  end

  # Exact name, else the one active-or-not horse whose name ends with " NAME".
  defp resolve(name, sex) do
    horses = Registry.list_horses()

    case Enum.find(horses, &(&1.name == name)) do
      nil ->
        matches =
          Enum.filter(horses, fn h ->
            String.ends_with?(h.name, " " <> name) and (sex == nil or h.sex in [sex, nil])
          end)

        case matches do
          [h] -> h.name
          [] -> Mix.raise("no horse named #{inspect(name)}")
          hs -> Mix.raise("#{inspect(name)} matches #{Enum.map_join(hs, ", ", & &1.name)}")
        end

      h ->
        h.name
    end
  end
end

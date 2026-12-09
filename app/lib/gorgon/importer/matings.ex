defmodule Gorgon.Importer.Matings do
  @moduledoc """
  Imports `matings.csv` (date, sire, dam, result, success_chance, male_chance,
  foal, notes, and optionally started_at: local `YYYY-MM-DD HH:MM`). The CSV is the source of truth: rows from it are replaced on
  every import.

  Recorded chances are checked against `Gorgon.Engine.Mating` using the
  parents' recorded stats; a mismatch is reported (usually a typo, otherwise
  evidence the formula is incomplete). A foal named on a row must have the
  same recorded parents.
  """

  import Ecto.Query

  alias Gorgon.Engine.Mating, as: Formula
  alias Gorgon.Importer.{CSV, Report}
  alias Gorgon.Registry
  alias Gorgon.Registry.Mating
  alias Gorgon.Repo

  def import_file(path, report \\ Report.new()) do
    case File.read(path) do
      {:ok, text} ->
        [header | rows] = CSV.parse_string(text, skip_headers: false)

        recs =
          rows
          |> Enum.reject(&(&1 == [""]))
          |> Enum.map(&(Enum.zip(header, &1) |> Map.new()))

        Repo.delete_all(from m in Mating, where: m.source == "csv")
        Enum.reduce(recs, report, &import_row/2)

      {:error, reason} ->
        Report.error(report, "#{path}: #{:file.format_error(reason)}")
    end
  end

  defp import_row(rec, report) do
    label = "matings.csv #{rec["date"]} #{rec["sire"]} x #{rec["dam"]}"

    with {:ok, date} <- Date.from_iso8601(rec["date"] || ""),
         {:ok, sire} <- horse(rec["sire"]),
         {:ok, dam} <- horse(rec["dam"]),
         {:ok, foal} <- horse(rec["foal"]),
         true <- rec["result"] in Mating.results() || {:error, {:result, rec["result"]}},
         {:ok, success} <- number(rec["success_chance"]),
         {:ok, male} <- number(rec["male_chance"]),
         {:ok, started} <- started_at(rec["started_at"]) do
      Repo.insert!(%Mating{
        sire_id: sire && sire.id,
        dam_id: dam && dam.id,
        foal_id: foal && foal.id,
        mated_on: date,
        result: rec["result"],
        success_chance: success,
        male_chance: male,
        notes: blank_to_nil(rec["notes"]),
        started_at: started,
        source: "csv"
      })

      report
      |> Report.count(:matings)
      |> check_chances(label, date, sire, dam, success, male)
      |> check_foal(label, sire, dam, foal)
    else
      {:error, {:unknown_horse, name}} -> Report.error(report, "#{label}: unknown horse #{name}")
      {:error, {:result, r}} -> Report.error(report, "#{label}: unknown result #{inspect(r)}")
      {:error, {:number, v}} -> Report.error(report, "#{label}: not a number: #{inspect(v)}")
      {:error, {:started_at, v}} -> Report.error(report, "#{label}: bad started_at #{inspect(v)}")
      {:error, _} -> Report.error(report, "#{label}: bad date #{inspect(rec["date"])}")
    end
  end

  defp check_chances(report, _label, _date, _sire, _dam, nil, nil), do: report

  defp check_chances(report, label, date, sire, dam, success, male) do
    v = sire && stat(sire)
    f = dam && stat(dam)

    case Formula.chances(v, f, date) do
      nil ->
        report

      expected ->
        misses =
          for {name, shown, want} <- [
                {"success", success, expected.success},
                {"male", male, expected.male}
              ],
              shown,
              abs(shown - want) > 0.001,
              do: "#{name} #{shown} (formula #{want})"

        report = Report.count(report, :mating_chances_checked)

        if misses == [],
          do: report,
          else:
            Report.warn(
              report,
              "#{label}: shown #{Enum.join(misses, ", ")} - typo, or the formula is incomplete"
            )
    end
  end

  defp check_foal(report, _label, _sire, _dam, nil), do: report

  defp check_foal(report, label, sire, dam, foal) do
    wrong =
      (sire && foal.sire_id && foal.sire_id != sire.id) ||
        (dam && foal.dam_id && foal.dam_id != dam.id)

    if wrong,
      do: Report.warn(report, "#{label}: #{foal.name}'s recorded parents differ from this row"),
      else: report
  end

  defp stat(horse) do
    case Registry.get_observation(horse.id) do
      nil -> nil
      obs -> obs.virility
    end
  end

  defp horse(name) when name in [nil, ""], do: {:ok, nil}

  defp horse(name) do
    case Registry.get_horse_by_name(name) do
      nil -> {:error, {:unknown_horse, name}}
      h -> {:ok, h}
    end
  end

  defp number(v) when v in [nil, ""], do: {:ok, nil}

  defp number(v) do
    case Float.parse(v) do
      {x, ""} -> {:ok, x}
      _ -> {:error, {:number, v}}
    end
  end

  @doc "Parses a `started_at` value: local `YYYY-MM-DD HH:MM` (seconds optional)."
  def started_at(v) when v in [nil, ""], do: {:ok, nil}

  def started_at(v) do
    text = String.trim(v)
    text = if String.length(text) == 16, do: text <> ":00", else: text

    case NaiveDateTime.from_iso8601(String.replace(text, " ", "T")) do
      {:ok, dt} -> {:ok, dt}
      _ -> {:error, {:started_at, v}}
    end
  end

  defp blank_to_nil(v) when v in [nil, ""], do: nil
  defp blank_to_nil(v), do: v
end

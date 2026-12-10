defmodule Gorgon.Importer.MatingLog do
  @moduledoc """
  Writes `matings.csv` (the source of truth for matings) one row at a time,
  so results can be recorded without editing the file by hand.

  A new result for a pair whose latest row is still open updates that row in
  place (keeping its date and notes): `pending` can become `pregnant`, `none`
  or `foal`; `pregnant` can become `foal` or `none`. Anything else appends a
  new row. Only the changed line is rewritten; other lines keep their
  content. The file's line ending (CRLF when saved by a spreadsheet app,
  else LF) is taken from the header line and used for every line.
  """

  alias Gorgon.Importer.CsvFile

  @header ~w(date sire dam result success_chance male_chance foal notes started_at)
  # Before 2026-12-08 the file had no started_at column; it is added (blank
  # on every older row) the first time the file is written.
  @old_header ~w(date sire dam result success_chance male_chance foal notes)
  @follows %{"pending" => ~w(pending pregnant none foal), "pregnant" => ~w(pregnant foal none)}

  @doc """
  `attrs`: `sire`, `dam`, `result` (full names), and optionally `date`
  (`Date`, default today on this Mac's local clock), `foal`,
  `success_chance`, `male_chance`, `notes`, `started_at`
  (`NaiveDateTime`, local; a new `pending` row defaults to now).
  Returns `{:updated | :appended, row_map}`.
  """
  def record(path, attrs) do
    file = upgrade(CsvFile.read(path))
    rows = CsvFile.rows(file)

    open =
      rows
      |> Enum.filter(fn {r, _} -> r && r["sire"] == attrs.sire && r["dam"] == attrs.dam end)
      |> List.last()

    case open do
      {r, idx} ->
        if attrs.result in Map.get(@follows, r["result"], []) do
          row = updated(r, attrs)
          file |> CsvFile.replace(idx, row) |> CsvFile.write()
          {:updated, row}
        else
          append(file, attrs)
        end

      nil ->
        append(file, attrs)
    end
  end

  defp upgrade(%CsvFile{header: @header} = f), do: f

  defp upgrade(%CsvFile{header: @old_header} = f) do
    %{
      f
      | header: @header,
        header_line: f.header_line <> ",started_at",
        lines: Enum.map(f.lines, &if(&1 == "", do: &1, else: &1 <> ","))
    }
  end

  defp upgrade(f), do: raise("unexpected matings.csv header: #{f.header_line}")

  defp updated(r, attrs) do
    r
    |> Map.put("result", attrs.result)
    |> put_if("foal", attrs[:foal])
    |> put_if("success_chance", num(attrs[:success_chance]))
    |> put_if("male_chance", num(attrs[:male_chance]))
    |> put_if("started_at", time(attrs[:started_at]))
    |> Map.update!("notes", &join_notes(&1, attrs[:notes]))
  end

  defp append(file, attrs) do
    row = %{
      "date" => Date.to_iso8601(attrs[:date] || NaiveDateTime.to_date(NaiveDateTime.local_now())),
      "sire" => attrs.sire,
      "dam" => attrs.dam,
      "result" => attrs.result,
      "success_chance" => num(attrs[:success_chance]) || "",
      "male_chance" => num(attrs[:male_chance]) || "",
      "foal" => attrs[:foal] || "",
      "notes" => attrs[:notes] || "",
      "started_at" => time(attrs[:started_at] || if(attrs.result == "pending", do: now())) || ""
    }

    file |> CsvFile.append(row) |> CsvFile.write()
    {:appended, row}
  end

  defp now, do: NaiveDateTime.local_now()

  defp time(nil), do: nil
  defp time(%NaiveDateTime{} = t), do: Calendar.strftime(t, "%Y-%m-%d %H:%M")

  defp put_if(map, _k, nil), do: map
  defp put_if(map, k, v), do: Map.put(map, k, v)

  defp join_notes(old, nil), do: old
  defp join_notes("", new), do: new
  defp join_notes(old, new), do: old <> "; " <> new

  defp num(nil), do: nil
  defp num(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 2)
  defp num(x), do: to_string(x)
end

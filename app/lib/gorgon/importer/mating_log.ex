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

  alias Gorgon.Importer.CSV

  @header ~w(date sire dam result success_chance male_chance foal notes)
  @follows %{"pending" => ~w(pregnant none foal), "pregnant" => ~w(foal none)}

  @doc """
  `attrs`: `sire`, `dam`, `result` (full names), and optionally `date`
  (`Date`, default today on this Mac's local clock), `foal`, `success_chance`, `male_chance`, `notes`.
  Returns `{:updated | :appended, row_map}`.
  """
  def record(path, attrs) do
    raw = path |> File.read!() |> String.split("\n")
    eol = if String.ends_with?(hd(raw), "\r"), do: "\r\n", else: "\n"
    lines = Enum.map(raw, &String.trim_trailing(&1, "\r"))
    {header_line, rest} = {hd(lines), tl(lines)}
    header = parse(header_line)
    if header != @header, do: raise("unexpected matings.csv header: #{header_line}")

    rows =
      Enum.map(rest, fn l -> if l == "", do: nil, else: Map.new(Enum.zip(header, parse(l))) end)

    open =
      rows
      |> Enum.with_index()
      |> Enum.filter(fn {r, _} -> r && r["sire"] == attrs.sire && r["dam"] == attrs.dam end)
      |> List.last()

    case open do
      {r, idx} ->
        if attrs.result in Map.get(@follows, r["result"], []),
          do: update(path, eol, header_line, rest, idx, r, attrs),
          else: append(path, eol, lines, attrs)

      nil ->
        append(path, eol, lines, attrs)
    end
  end

  defp update(path, eol, header_line, rest, idx, r, attrs) do
    row =
      r
      |> Map.put("result", attrs.result)
      |> put_if("foal", attrs[:foal])
      |> put_if("success_chance", num(attrs[:success_chance]))
      |> put_if("male_chance", num(attrs[:male_chance]))
      |> Map.update!("notes", &join_notes(&1, attrs[:notes]))

    rest = List.replace_at(rest, idx, encode(row))
    File.write!(path, Enum.join([header_line | rest], eol))
    {:updated, row}
  end

  defp append(path, eol, lines, attrs) do
    row = %{
      "date" => Date.to_iso8601(attrs[:date] || NaiveDateTime.to_date(NaiveDateTime.local_now())),
      "sire" => attrs.sire,
      "dam" => attrs.dam,
      "result" => attrs.result,
      "success_chance" => num(attrs[:success_chance]) || "",
      "male_chance" => num(attrs[:male_chance]) || "",
      "foal" => attrs[:foal] || "",
      "notes" => attrs[:notes] || ""
    }

    # Keep a trailing newline if the file had one.
    {body, tail} =
      if List.last(lines) == "", do: {Enum.drop(lines, -1), [""]}, else: {lines, []}

    File.write!(path, Enum.join(body ++ [encode(row)] ++ tail, eol))
    {:appended, row}
  end

  defp put_if(map, _k, nil), do: map
  defp put_if(map, k, v), do: Map.put(map, k, v)

  defp join_notes(old, nil), do: old
  defp join_notes("", new), do: new
  defp join_notes(old, new), do: old <> "; " <> new

  defp num(nil), do: nil
  defp num(x) when is_float(x), do: :erlang.float_to_binary(x, decimals: 2)
  defp num(x), do: to_string(x)

  defp parse(line), do: line |> CSV.parse_string(skip_headers: false) |> hd()

  defp encode(row),
    do: @header |> Enum.map(&Map.get(row, &1, "")) |> Enum.map_join(",", &quote_field/1)

  defp quote_field(v) do
    v = to_string(v)

    if String.contains?(v, [",", "\"", "\n"]),
      do: "\"" <> String.replace(v, "\"", "\"\"") <> "\"",
      else: v
  end
end

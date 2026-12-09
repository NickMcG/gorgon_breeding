defmodule Gorgon.Importer.PreviewText do
  @moduledoc """
  Reads the stable preview's info list from OCR lines
  (`%{"text", "x", "y", "w", "h"}`, screen pixels). The game lists labels in
  one column and values in a second column on the same row; OCR sometimes
  merges the two ("Temperament 75"). A value reading "100+" is a capped stat
  and counts as 100.

  Returns `%{name, breed, father, mother, husbandry, sex, stats, capped, missing}`
  where `stats` maps stat names to integers, `capped` lists stats shown as
  "100+", and `missing` lists stats that were not readable (e.g. the window
  was too short to show them). Fertility is stored as virility; `sex` is
  "female" when the Fertility label was read, "male" for Virility.
  """

  @labels [
    {"name", "Name:"},
    {"breed", "Breed:"},
    {"husbandry", "Husbandry:"},
    {"father", "Father:"},
    {"mother", "Mother:"},
    {"temperament", "Temperament"},
    {"toughness", "Toughness"},
    {"ruggedness", "Ruggedness"},
    {"enthusiasm", "Enthusiasm"},
    {"friendliness", "Friendliness"},
    {"intelligence", "Intelligence"},
    {"virility", "Virility"},
    {"virility", "Fertility"}
  ]

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)

  def stats, do: @stats

  def parse(lines) do
    found =
      for line <- lines,
          {key, label} <- @labels,
          String.starts_with?(String.downcase(line["text"]), String.downcase(label)),
          into: %{} do
        inline = line["text"] |> String.slice(String.length(label)..-1//1) |> String.trim()
        value = if inline != "", do: inline, else: value_beside(line, lines)
        {key, {value, line}}
      end

    fields = Map.new(found, fn {k, {v, _}} -> {k, v} end)

    {stats, capped, missing} =
      Enum.reduce(@stats, {%{}, [], []}, fn s, {st, cap, miss} ->
        case stat_value(fields[s]) do
          {:ok, v, capped?} -> {Map.put(st, s, v), if(capped?, do: [s | cap], else: cap), miss}
          :error -> {st, cap, [s | miss]}
        end
      end)

    %{
      name: fields["name"],
      breed: fields["breed"] && strip_abbrev(fields["breed"]),
      father: fields["father"],
      mother: fields["mother"],
      husbandry: fields["husbandry"],
      sex: sex(lines),
      stats: stats,
      capped: Enum.reverse(capped),
      missing: Enum.reverse(missing),
      # Where to look again for a missing stat whose label was read: the
      # label and its value cell together (Vision tends to skip a lone
      # digit, but reads "Intelligence 0" as one line).
      retry:
        for s <- Enum.reverse(missing), {_, line} = found[s] || {nil, nil}, line, into: %{} do
          {s, {line["x"] - 8, line["y"] - 8, 320, line["h"] + 16}}
        end
    }
  end

  @doc """
  Fills stats from a second read of their label + value boxes
  (`%{stat => [text]}`).
  """
  def fill(parsed, reread) do
    Enum.reduce(reread, parsed, fn {s, texts}, p ->
      value =
        texts
        |> Enum.join(" ")
        |> String.replace(~r/^\s*[A-Za-z]+:?/, "")
        |> String.replace(" ", "")

      case stat_value(value) do
        {:ok, v, capped?} ->
          %{
            p
            | stats: Map.put(p.stats, s, v),
              capped: if(capped?, do: p.capped ++ [s], else: p.capped),
              missing: List.delete(p.missing, s),
              retry: Map.delete(p.retry, s)
          }

        :error ->
          p
      end
    end)
  end

  # The value line: right of the label, vertically overlapping it; the
  # nearest one wins.
  defp value_beside(label, lines) do
    lc = label["y"] + label["h"] / 2
    right = label["x"] + label["w"]

    lines
    |> Enum.filter(fn l ->
      l["x"] >= right and abs(l["y"] + l["h"] / 2 - lc) <= max(label["h"], 20) * 0.6
    end)
    |> Enum.min_by(& &1["x"], fn -> nil end)
    |> case do
      nil -> nil
      l -> String.trim(l["text"])
    end
  end

  @doc "Parses a stat cell: `{:ok, value, capped?}` or `:error`."
  def stat_value(nil), do: :error

  def stat_value(text) do
    t = text |> String.trim() |> String.replace(~r/[Oo]/, "0")

    case Regex.run(~r/^(\d{1,3})(\+?)$/, t) do
      [_, n, plus] ->
        v = String.to_integer(n)
        if v <= 100, do: {:ok, v, plus == "+"}, else: :error

      _ ->
        :error
    end
  end

  # Mares show "Fertility", stallions "Virility" (the same stat).
  defp sex(lines) do
    labels = Enum.map(lines, &String.downcase(&1["text"]))

    cond do
      Enum.any?(labels, &String.starts_with?(&1, "fertility")) -> "female"
      Enum.any?(labels, &String.starts_with?(&1, "virility")) -> "male"
      true -> nil
    end
  end

  # "Standardbred (Sb)" -> "Standardbred"
  defp strip_abbrev(breed), do: breed |> String.replace(~r/\s*\([^)]*\)\s*$/, "") |> String.trim()
end

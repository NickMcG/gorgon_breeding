defmodule Gorgon.Importer.CsvFile do
  @moduledoc """
  Line-preserving edits of the tracking CSVs (`matings.csv`,
  `horse_stats.csv`): read once, replace or append single lines, write back.
  Untouched lines keep their content; every line gets the file's own line
  ending (CRLF when saved by a spreadsheet app, else LF, taken from the
  header). Assumes one record per line (no line breaks inside fields), which
  holds for both files.
  """

  alias Gorgon.Importer.CSV

  defstruct [:path, :eol, :header_line, :header, :lines, :trailing]

  def read(path) do
    raw = path |> File.read!() |> String.split("\n")
    eol = if String.ends_with?(hd(raw), "\r"), do: "\r\n", else: "\n"
    [header_line | lines] = Enum.map(raw, &String.trim_trailing(&1, "\r"))

    {lines, trailing} =
      if List.last(lines) == "", do: {Enum.drop(lines, -1), true}, else: {lines, false}

    %__MODULE__{
      path: path,
      eol: eol,
      header_line: header_line,
      header: parse(header_line),
      lines: lines,
      trailing: trailing
    }
  end

  @doc "Every line as `{row_map | nil, index}` (nil for blank lines)."
  def rows(%__MODULE__{header: h, lines: lines}) do
    lines
    |> Enum.map(fn l -> if l == "", do: nil, else: Map.new(Enum.zip(h, parse(l))) end)
    |> Enum.with_index()
  end

  def replace(%__MODULE__{} = f, idx, row),
    do: %{f | lines: List.replace_at(f.lines, idx, encode(f.header, row))}

  def append(%__MODULE__{} = f, row), do: %{f | lines: f.lines ++ [encode(f.header, row)]}

  def write(%__MODULE__{} = f) do
    body = Enum.join([f.header_line | f.lines], f.eol)
    File.write!(f.path, if(f.trailing or f.lines == [], do: body <> f.eol, else: body))
    f
  end

  def parse(line), do: line |> CSV.parse_string(skip_headers: false) |> hd()

  def encode(header, row),
    do: header |> Enum.map(&Map.get(row, &1, "")) |> Enum.map_join(",", &quote_field/1)

  defp quote_field(nil), do: ""

  defp quote_field(v) do
    v = to_string(v)

    if String.contains?(v, [",", "\"", "\n", "\r"]),
      do: "\"" <> String.replace(v, "\"", "\"\"") <> "\"",
      else: v
  end
end

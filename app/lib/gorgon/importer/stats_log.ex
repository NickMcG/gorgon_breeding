defmodule Gorgon.Importer.StatsLog do
  @moduledoc """
  Writes `horse_stats.csv` (the source of truth for what was seen in game)
  one row at a time: change fields of a horse's row, or add a new horse.
  Unknown column names are refused, so a typo cannot add a column.
  """

  alias Gorgon.Importer.CsvFile

  @doc "`name`'s row as `%{column => value}`, or nil."
  def get(path, name) do
    if File.exists?(path) do
      Enum.find_value(CsvFile.rows(CsvFile.read(path)), fn {r, _} ->
        r && r["name"] == name && r
      end)
    end
  end

  @doc "The file's column names."
  def columns(path), do: CsvFile.read(path).header

  @doc "Sets `changes` (`%{column => value}`) on `name`'s row. `{:ok, row}` or `{:error, reason}`."
  def update(path, name, changes) do
    file = CsvFile.read(path)

    found = Enum.find(CsvFile.rows(file), fn {r, _} -> r && r["name"] == name end)

    cond do
      found == nil ->
        {:error, {:unknown_horse, name}}

      (bad = known_columns(file, changes)) != :ok ->
        bad

      true ->
        {row, idx} = found
        row = Map.merge(row, stringify(changes))
        file |> CsvFile.replace(idx, row) |> CsvFile.write()
        {:ok, row}
    end
  end

  @doc "Adds a row for a horse not in the file yet. `{:ok, row}` or `{:error, reason}`."
  def add(path, row) do
    file = CsvFile.read(path)
    name = row["name"] || row[:name]

    cond do
      name in [nil, ""] ->
        {:error, :no_name}

      Enum.any?(CsvFile.rows(file), fn {r, _} -> r && r["name"] == name end) ->
        {:error, {:exists, name}}

      true ->
        with :ok <- known_columns(file, row) do
          row = stringify(row)
          file |> CsvFile.append(row) |> CsvFile.write()
          {:ok, row}
        end
    end
  end

  @doc "Marks a horse released on `date` (the record stays, for pedigree and fitting)."
  def release(path, name, %Date{} = date),
    do: update(path, name, %{"status" => "released", "released_on" => Date.to_iso8601(date)})

  defp known_columns(file, changes) do
    case Enum.reject(Map.keys(stringify(changes)), &(&1 in file.header)) do
      [] -> :ok
      cols -> {:error, {:unknown_columns, cols}}
    end
  end

  defp stringify(map),
    do: Map.new(map, fn {k, v} -> {to_string(k), if(is_nil(v), do: "", else: to_string(v))} end)
end

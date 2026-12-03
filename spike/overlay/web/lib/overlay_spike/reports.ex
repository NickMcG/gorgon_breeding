defmodule OverlaySpike.Reports do
  @moduledoc """
  Read-only view of the game's Reports folder. Never writes or deletes there.
  """

  @default_dir Path.expand(
                 "~/Library/Application Support/unity.Elder Game.Project Gorgon/Reports"
               )

  def dir, do: Application.get_env(:overlay_spike, :reports_dir, @default_dir)

  @doc "Regular files in `dir`, newest first. `{:error, reason}` if unreadable."
  def list(dir \\ dir()) do
    with {:ok, names} <- File.ls(dir) do
      files =
        for name <- names,
            not String.starts_with?(name, "."),
            path = Path.join(dir, name),
            {:ok, %File.Stat{type: :regular} = stat} <- [File.stat(path, time: :posix)] do
          %{name: name, path: path, size: stat.size, mtime: stat.mtime}
        end

      {:ok, Enum.sort_by(files, &{&1.mtime, &1.name}, :desc)}
    end
  end

  @doc "Entity name of the newest `Genes_*.txt` file, or nil."
  def newest_entity(files) do
    with %{path: path} <- Enum.find(files, &genome_file?(&1.name)),
         {:ok, text} <- File.read(path) do
      overview_value(text, "Entity")
    else
      _ -> nil
    end
  end

  def genome_file?(name),
    do: String.starts_with?(name, "Genes_") and String.ends_with?(name, ".txt")

  @doc "Value of `key=` within the `[Overview]` section."
  def overview_value(text, key) do
    text
    |> String.split(~r/\R/)
    |> Enum.drop_while(&(String.trim(&1) != "[Overview]"))
    |> Enum.drop(1)
    |> Enum.take_while(&(not String.starts_with?(String.trim(&1), "[")))
    |> Enum.find_value(fn line ->
      case String.split(line, "=", parts: 2) do
        [^key, value] -> String.trim(value)
        _ -> nil
      end
    end)
  end
end

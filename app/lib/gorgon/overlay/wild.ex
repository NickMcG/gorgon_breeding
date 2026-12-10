defmodule Gorgon.Overlay.Wild do
  @moduledoc """
  Gene hunting in the overlay. Every uncaptured wild horse export
  (`Genes_WildHorse.txt`, imported by the watcher as a `candidate` horse and
  archived) gets an entry; what Nick enters about it (sex, breed shown,
  headgear, decision, notes) is kept in `docs/data/wild_horses.csv`, one row
  per candidate, keyed by `candidate` (the first 8 characters of its
  export's content hash). The row is written on the first edit.

  Decisions: `open` (default), `captured`, `passed`. A candidate whose genome
  was later linked to a stable horse (same genome exported under its stable
  name) shows as captured, with that name.
  """

  import Ecto.Query

  alias Gorgon.Importer.CsvFile
  alias Gorgon.Overlay
  alias Gorgon.Registry.{Genome, Horse}
  alias Gorgon.Repo

  @header ~w(candidate seen_at sex breed horns decision captured_as notes)
  @decisions ~w(open captured passed)
  @headgear ~w(none horn antlers)

  # The watcher's file and its archived copies (Genes_WildHorse_<UTC>.txt).
  @source ~r/^Genes_WildHorse(_\d{8}T\d{6}Z)?\.txt$/

  def path, do: Path.join(Overlay.data_dir(), "wild_horses.csv")
  def decisions, do: @decisions
  def headgear_choices, do: @headgear

  @doc """
  Every wild candidate, newest first: `%{id, name, status, states, seen_at,
  sex, breed, horns, decision, captured_as, notes}` (seen_at local time).
  """
  def list do
    rows = read_rows()

    Repo.all(
      from g in Genome,
        join: h in Horse,
        on: h.id == g.horse_id,
        where: like(g.source_path, "%Genes_WildHorse%"),
        order_by: [desc: g.captured_at, desc: g.id],
        select: {g, h}
    )
    |> Enum.filter(fn {g, _} -> Regex.match?(@source, Path.basename(g.source_path || "")) end)
    |> Enum.uniq_by(fn {_, h} -> h.id end)
    |> Enum.map(fn {g, h} -> entry(g, h, rows) end)
  end

  def get(id), do: Enum.find(list(), &(&1.id == id))

  @doc "Candidates still to decide (open and not in the stable): the strip's badge."
  def open_count, do: Enum.count(list(), &open?/1)

  def open?(e), do: e.decision == "open" and e.status == "candidate"

  defp entry(g, h, rows) do
    id = String.slice(g.content_hash, 0, 8)
    row = rows[id] || %{}
    linked = h.status != "candidate"
    blank = fn k -> if row[k] in [nil, ""], do: nil, else: row[k] end

    %{
      id: id,
      name: h.name,
      status: h.status,
      states: Gorgon.Registry.current_states(h.id),
      seen_at: g.captured_at && Overlay.local(g.captured_at),
      sex: blank.("sex"),
      breed: blank.("breed"),
      horns: blank.("horns"),
      decision: if(linked, do: "captured", else: blank.("decision") || "open"),
      captured_as: if(linked, do: h.name, else: blank.("captured_as")),
      notes: blank.("notes")
    }
  end

  @doc """
  Records fields for a candidate (string keys from `@header`, except
  `candidate` and `seen_at`); blank clears. Creates the file or row as
  needed. Returns `{:ok, entry}` or `{:error, message}`.
  """
  def update(id, changes) do
    with %{} = e <- get(id) || {:error, "no wild candidate #{id}"},
         :ok <- validate(changes) do
      changes = Map.take(changes, @header -- ~w(candidate seen_at))
      file = ensure_file()

      existing = Enum.find(CsvFile.rows(file), fn {r, _} -> r && r["candidate"] == id end)

      file =
        case existing do
          {r, idx} ->
            CsvFile.replace(file, idx, Map.merge(r, changes))

          nil ->
            base = %{
              "candidate" => id,
              "seen_at" => e.seen_at && NaiveDateTime.to_string(e.seen_at) |> String.slice(0, 16),
              "decision" => "open"
            }

            CsvFile.append(file, Map.merge(base, changes))
        end

      CsvFile.write(file)
      Overlay.broadcast(:wild)
      {:ok, get(id)}
    end
  end

  defp validate(changes) do
    cond do
      changes["sex"] not in [nil, "", "male", "female"] -> {:error, "sex must be male or female"}
      changes["decision"] not in [nil | @decisions] -> {:error, "unknown decision"}
      true -> :ok
    end
  end

  defp ensure_file do
    unless File.exists?(path()) do
      File.mkdir_p!(Path.dirname(path()))
      File.write!(path(), Enum.join(@header, ",") <> "\n")
    end

    CsvFile.read(path())
  end

  defp read_rows do
    if File.exists?(path()) do
      for {r, _} <- CsvFile.rows(CsvFile.read(path())), r, into: %{}, do: {r["candidate"], r}
    else
      %{}
    end
  end
end

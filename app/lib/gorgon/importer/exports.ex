defmodule Gorgon.Importer.Exports do
  @moduledoc """
  Imports `Genes_*.txt` exports from a folder. The folder is only read,
  except that with `archive_dir:` an uncaptured wild horse export
  (`Genes_WildHorse.txt`) is moved there after a successful import, so the
  game can export the next one. Nothing is ever deleted.
  """

  alias Gorgon.Genetics.ExportParser
  alias Gorgon.Importer.Report
  alias Gorgon.Registry
  alias Gorgon.Species

  @wild_candidate_file "Genes_WildHorse.txt"

  def import_dir(dir, opts \\ [], report \\ Report.new()) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.filter(&(String.starts_with?(&1, "Genes_") and String.ends_with?(&1, ".txt")))
        |> Enum.sort()
        |> Enum.reduce(report, &import_file(Path.join(dir, &1), opts, &2))

      {:error, reason} ->
        Report.error(report, "exports folder #{dir}: #{:file.format_error(reason)}")
    end
  end

  @doc """
  Imports one export. Options: `:archive_dir` (move `Genes_WildHorse.txt`
  there after import), `:candidates` (treat every file as an uncaptured wild
  horse, as for the archived `Genes_WildHorse_<UTC>.txt` copies).
  """
  def import_file(path, opts \\ [], report \\ Report.new()) do
    name = Path.basename(path)

    with {:ok, text} <- File.read(path),
         {:ok, parsed} <- ExportParser.parse(text),
         {:ok, profile} <- Species.for_genome(parsed.overview["Genome"]),
         {:ok, states} <- ExportParser.to_states(parsed, profile.layout()),
         entity when is_binary(entity) and entity != "" <-
           parsed.overview["Entity"] || {:error, :missing_entity} do
      attrs = %{
        states: states,
        source: "export",
        source_path: path,
        raw_text: text,
        content_hash: Gorgon.Registry.Genome.hash(text),
        character: parsed.overview["Character"],
        format: parsed.overview["Format"],
        captured_at: mtime(path)
      }

      if name == @wild_candidate_file or opts[:candidates] == true,
        do: import_candidate(entity, attrs, opts, report),
        else: import_named(entity, attrs, report)
    else
      {:error, reason} -> Report.error(report, "#{name}: #{format_error(reason)}")
    end
  end

  defp import_named(entity, attrs, report) do
    case Registry.get_horse_by_name(entity) do
      nil ->
        case Registry.horses_with_states(attrs.states) do
          [] ->
            {:ok, horse} = Registry.upsert_horse(entity)
            add(horse, attrs, report |> Report.count(:horses_created))

          [%{status: "candidate"} = candidate] ->
            {:ok, horse} = Registry.update_horse(candidate, %{name: entity, status: "active"})

            report
            |> Report.info(
              "#{entity}: same genome as wild candidate #{candidate.name}; linked as captured"
            )
            |> then(&add(horse, attrs, &1))

          [other | _] ->
            report
            |> Report.count(:possible_renames)
            |> Report.warn(
              "#{entity}: genome is identical to #{other.name}. If the horse was renamed, run " <>
                ~s|mix gorgon.rename "#{other.name}" "#{entity}"|
            )
        end

      horse ->
        add(horse, attrs, report)
    end
  end

  defp import_candidate(entity, attrs, opts, report) do
    report =
      cond do
        Registry.genome_hash_exists?(attrs.content_hash) ->
          Report.count(report, :skipped_duplicates)

        (existing = Registry.horses_with_states(attrs.states)) != [] ->
          report
          |> Report.count(:skipped_duplicates)
          |> Report.info("wild candidate matches #{hd(existing).name}; not added again")

        true ->
          name = "#{entity} candidate #{String.slice(attrs.content_hash, 0, 8)}"
          {:ok, horse} = Registry.upsert_horse(name, %{origin: "wild", status: "candidate"})

          report
          |> Report.count(:candidates_created)
          |> Report.info("new wild candidate #{name}: judged on the Wild tab")
          |> then(&add(horse, attrs, &1))
      end

    case opts[:archive_dir] do
      nil -> report
      dir -> archive(attrs.source_path, dir, report)
    end
  end

  defp add(horse, attrs, report) do
    if Registry.genome_hash_exists?(horse.id, attrs.content_hash) do
      Report.count(report, :skipped_duplicates)
    else
      case Registry.add_genome(horse, attrs) do
        {:ok, _} ->
          Report.count(report, :genomes_added)

        {:error, {:conflict, indices}} ->
          Report.error(
            report,
            "#{horse.name}: export disagrees with recorded genome at #{length(indices)} known positions; not imported"
          )

        {:error, changeset} ->
          Report.error(report, "#{horse.name}: #{inspect(changeset.errors)}")
      end
    end
  end

  defp archive(path, dir, report) do
    stamp = DateTime.utc_now() |> Calendar.strftime("%Y%m%dT%H%M%SZ")
    dest = Path.join(dir, "Genes_WildHorse_#{stamp}.txt")

    with :ok <- File.mkdir_p(dir),
         false <- File.exists?(dest),
         :ok <- move(path, dest) do
      report
      |> Report.count(:archived)
      |> Report.info("archived #{Path.basename(path)} to #{dest}")
    else
      true -> Report.error(report, "could not archive #{path}: #{dest} already exists")
      {:error, reason} -> Report.error(report, "could not archive #{path}: #{inspect(reason)}")
    end
  end

  # rename is atomic on one volume; across volumes copy, verify, then remove
  # the original (it is a move, the content is kept in the archive).
  defp move(from, to) do
    case File.rename(from, to) do
      :ok ->
        :ok

      {:error, :exdev} ->
        with :ok <- File.cp(from, to),
             true <- File.read!(from) == File.read!(to) || {:error, :copy_mismatch} do
          File.rm(from)
        end

      error ->
        error
    end
  end

  defp mtime(path) do
    case File.stat(path, time: :posix) do
      {:ok, %{mtime: t}} -> DateTime.from_unix!(t)
      _ -> nil
    end
  end

  defp format_error(reason) when is_atom(reason), do: :file.format_error(reason) |> to_string()
  defp format_error(reason), do: inspect(reason)
end

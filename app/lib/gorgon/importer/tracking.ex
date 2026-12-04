defmodule Gorgon.Importer.Tracking do
  @moduledoc """
  Imports Nick's design-phase tracking sheets as partial genome snapshots:

    * `selector_combos.csv` - one column per breed (its switch chromosome),
      plus `example_name` and `notes` (the breed shown, `???` if unknown)
    * `horn_combos.csv` - `combo` (the profile's `:horn` region, 160
      positions), `example_name`, `notes`; every row is a horn failure

  Horses only seen here are released ones, so new rows get status `released`.
  """

  alias Gorgon.Genetics.Genome
  alias Gorgon.Importer.{CSV, Report}
  alias Gorgon.Registry
  alias Gorgon.Registry.TraitTrial
  alias Gorgon.Repo

  def import_dir(dir, profile, report \\ Report.new()) do
    report
    |> import_selectors(Path.join(dir, "selector_combos.csv"), profile)
    |> import_horns(Path.join(dir, "horn_combos.csv"), profile)
  end

  def import_selectors(report, path, profile) do
    with_rows(report, path, fn header, rows, report ->
      breeds = Enum.filter(header, &profile_breed?(profile, &1))

      Enum.reduce(rows, report, fn row, report ->
        rec = Enum.zip(header, row) |> Map.new()

        pairs =
          Enum.flat_map(breeds, fn b ->
            Enum.zip(profile.region({:switch, b}), String.graphemes(rec[b]))
          end)

        report =
          add_snapshot(report, profile, rec["example_name"], pairs, "selector_csv", path, row)

        case rec["notes"] do
          breed when is_binary(breed) ->
            if profile_breed?(profile, breed),
              do: note_breed(rec["example_name"], breed),
              else: :ok

            report

          _ ->
            report
        end
      end)
    end)
  end

  def import_horns(report, path, profile) do
    region = profile.region(:horn)

    with_rows(report, path, fn header, rows, report ->
      Enum.reduce(rows, report, fn row, report ->
        rec = Enum.zip(header, row) |> Map.new()
        combo = rec["combo"]

        if String.length(combo) != length(region) do
          Report.error(
            report,
            "horn_combos.csv #{rec["example_name"]}: combo has #{String.length(combo)} states, expected #{length(region)}"
          )
        else
          pairs = Enum.zip(region, String.graphemes(combo))

          report =
            add_snapshot(report, profile, rec["example_name"], pairs, "horn_csv", path, row)

          add_horn_trial(rec, row, report, profile)
        end
      end)
    end)
  end

  defp add_snapshot(report, profile, name, pairs, source, path, row) do
    states = Genome.put(Genome.unknown(profile.layout().total), pairs)
    raw = Enum.join(row, ",")
    hash = Gorgon.Registry.Genome.hash(source <> ":" <> raw)

    {:ok, horse} =
      case Registry.get_horse_by_name(name) do
        nil -> Registry.upsert_horse(name, %{status: "released"})
        horse -> {:ok, horse}
      end

    cond do
      not Genome.valid_states?(states) ->
        Report.error(report, "#{Path.basename(path)} #{name}: invalid states")

      Registry.genome_hash_exists?(horse.id, hash) ->
        Report.count(report, :skipped_duplicates)

      true ->
        case Registry.add_genome(horse, %{
               states: states,
               source: source,
               source_path: path,
               raw_text: raw,
               content_hash: hash
             }) do
          {:ok, _} ->
            Report.count(report, :csv_snapshots_added)

          {:error, {:conflict, idx}} ->
            Report.error(
              report,
              "#{Path.basename(path)} #{name}: disagrees with recorded genome at #{length(idx)} positions; row skipped"
            )
        end
    end
  end

  # A horn_combos.csv row is a horse with no headgear: a failure for both
  # the `horn` and the combined `headgear` trait.
  defp add_horn_trial(rec, row, report, profile) do
    horse = Registry.get_horse_by_name!(rec["example_name"])
    hash = Gorgon.Registry.Genome.hash("horn_csv:" <> Enum.join(row, ","))
    genome = Repo.get_by(Gorgon.Registry.Genome, horse_id: horse.id, content_hash: hash)

    if is_nil(genome) do
      report
    else
      Enum.reduce(["horn", "headgear"], report, fn trait, report ->
        if Repo.get_by(TraitTrial, trait: trait, genome_id: genome.id) do
          report
        else
          Repo.insert!(%TraitTrial{
            species: profile.name(),
            trait: trait,
            horse_id: horse.id,
            genome_id: genome.id,
            present: false,
            source: "horn_csv",
            notes: blank(rec["notes"])
          })

          if trait == "horn", do: Report.count(report, :horn_trials), else: report
        end
      end)
    end
  end

  defp note_breed(name, breed) do
    horse = Registry.get_horse_by_name!(name)

    case Registry.get_observation(horse.id) do
      %{breed_shown: b} when is_binary(b) -> :ok
      _ -> Registry.upsert_observation(horse.id, %{breed_shown: breed, source: "selector_csv"})
    end
  end

  defp profile_breed?(profile, name), do: Enum.any?(profile.breeds(), &(&1.name == name))

  defp with_rows(report, path, fun) do
    case File.read(path) do
      {:ok, text} ->
        [header | rows] = CSV.parse_string(text, skip_headers: false)
        fun.(header, Enum.reject(rows, &(&1 == [""])), report)

      {:error, reason} ->
        Report.error(report, "#{path}: #{:file.format_error(reason)}")
    end
  end

  defp blank(v) when v in [nil, ""], do: nil
  defp blank(v), do: v
end

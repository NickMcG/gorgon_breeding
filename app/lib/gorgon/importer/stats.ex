defmodule Gorgon.Importer.Stats do
  @moduledoc """
  Imports `horse_stats.csv`: sex, status, parents and what the game showed
  (breed, stats, height vs a reference horse, visuals, horns). Blank cells
  leave existing values alone.
  """

  alias Gorgon.Importer.{CSV, Report}
  alias Gorgon.Registry
  alias Gorgon.Registry.TraitTrial
  alias Gorgon.Repo

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)
  @visuals ~w(coat markings mane effects notes)

  def import_file(path, report \\ Report.new()) do
    case File.read(path) do
      {:ok, text} ->
        [header | rows] = CSV.parse_string(text, skip_headers: false)
        height_col = Enum.find(header, &String.starts_with?(&1, "height_vs_"))

        recs =
          rows
          |> Enum.reject(&(&1 == [""]))
          |> Enum.map(&(Enum.zip(header, &1) |> Map.new()))

        # Two passes: a parent may appear further down the file.
        report = Enum.reduce(recs, report, &import_row(&1, height_col, &2))
        Enum.reduce(recs, report, &link_parents/2)

      {:error, reason} ->
        Report.error(report, "#{path}: #{:file.format_error(reason)}")
    end
  end

  defp import_row(rec, height_col, report) do
    name = rec["name"]

    with {:ok, horse} <- Registry.upsert_horse(name, horse_attrs(rec)),
         {:ok, _} <- Registry.upsert_observation(horse.id, observation_attrs(rec, height_col)) do
      report
      |> Report.count(:stat_rows)
      |> record_horns(horse, blank(rec["horns"]))
    else
      {:error, %Ecto.Changeset{} = cs} -> Report.error(report, "#{name}: #{inspect(cs.errors)}")
    end
  end

  defp link_parents(rec, report) do
    with {:ok, sire} <- parent(rec["sire"]),
         {:ok, dam} <- parent(rec["dam"]),
         true <- not is_nil(sire || dam) || :none,
         horse when not is_nil(horse) <- Registry.get_horse_by_name(rec["name"]),
         {:ok, _} <-
           Registry.update_horse(horse, %{
             sire_id: sire && sire.id,
             dam_id: dam && dam.id,
             parentage_source: "record",
             origin: "bred"
           }) do
      report
    else
      :none ->
        report

      nil ->
        report

      {:error, {:unknown_parent, p}} ->
        Report.error(report, "#{rec["name"]}: parent #{p} is not in the registry")

      {:error, %Ecto.Changeset{} = cs} ->
        Report.error(report, "#{rec["name"]}: #{inspect(cs.errors)}")
    end
  end

  # `horns`: `none`, or the headgear seen (e.g. "unicorn horn", "deer
  # antlers", "moose antlers"). Every value becomes trials for three traits:
  # `headgear` (any), `horn` and `antler` (by the word used), tied to the
  # horse's latest genome snapshot; skipped until the horse has one.
  defp headgear("none"), do: {:ok, %{"headgear" => false, "horn" => false, "antler" => false}}

  defp headgear(value) do
    cond do
      value =~ "antler" -> {:ok, %{"headgear" => true, "horn" => false, "antler" => true}}
      value =~ "horn" -> {:ok, %{"headgear" => true, "horn" => true, "antler" => false}}
      true -> :error
    end
  end

  defp record_horns(report, _horse, nil), do: report

  defp record_horns(report, horse, value) do
    case {headgear(String.downcase(value)), Registry.list_genomes(horse.id)} do
      {:error, _} ->
        Report.error(
          report,
          "#{horse.name}: horns must be none or name the headgear with \"horn\" or \"antler\" (got #{value})"
        )

      {{:ok, _}, []} ->
        Report.warn(report, "#{horse.name}: horns recorded but no genome yet; trial skipped")

      {{:ok, traits}, genomes} ->
        genome = List.last(genomes)
        note = if value == "none", do: nil, else: value

        Enum.reduce(Enum.sort(traits), report, fn {trait, present}, report ->
          case Repo.get_by(TraitTrial, trait: trait, genome_id: genome.id) do
            nil ->
              Repo.insert!(%TraitTrial{
                species: genome.species,
                trait: trait,
                horse_id: horse.id,
                genome_id: genome.id,
                present: present,
                source: "horse_stats_csv",
                notes: note
              })

              Report.count(report, :trait_trials)

            %TraitTrial{present: ^present} ->
              report

            trial ->
              trial |> Ecto.Changeset.change(present: present) |> Repo.update!()
              Report.count(report, :trait_trials_changed)
          end
        end)
    end
  end

  defp horse_attrs(rec) do
    %{
      sex: blank(rec["sex"]),
      status: blank(rec["status"]),
      released_on: blank(rec["released_on"])
    }
    |> reject_nil()
  end

  defp observation_attrs(rec, height_col) do
    height =
      case height_col && blank(rec[height_col]) do
        nil -> %{}
        rel -> %{height_relation: rel, height_reference: reference_name(height_col)}
      end

    (@stats ++ @visuals ++ ["breed"])
    |> Map.new(fn
      "breed" -> {:breed_shown, blank(rec["breed"])}
      k -> {String.to_existing_atom(k), blank(rec[k])}
    end)
    |> Map.merge(height)
    |> reject_nil()
    |> Map.put(:source, "horse_stats_csv")
  end

  # "height_vs_197" -> the horse whose name ends in " 197"
  defp reference_name("height_vs_" <> ref) do
    Registry.list_horses()
    |> Enum.find(&String.ends_with?(&1.name, " " <> ref))
    |> case do
      nil -> ref
      horse -> horse.name
    end
  end

  defp parent(nil), do: {:ok, nil}
  defp parent(""), do: {:ok, nil}

  defp parent(name) do
    case Registry.get_horse_by_name(name) do
      nil -> {:error, {:unknown_parent, name}}
      horse -> {:ok, horse}
    end
  end

  defp reject_nil(map), do: map |> Enum.reject(fn {_, v} -> is_nil(v) end) |> Map.new()

  defp blank(v) when v in [nil, ""], do: nil
  defp blank(v), do: String.trim(v)
end

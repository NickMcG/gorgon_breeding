defmodule Gorgon.Registry do
  @moduledoc "Horses, genome snapshots and observations."

  import Ecto.Query

  alias Gorgon.Genetics.Genome, as: G
  alias Gorgon.Repo
  alias Gorgon.Registry.{Genome, Horse, Observation}

  def get_horse_by_name(name), do: Repo.get_by(Horse, name: name)

  def get_horse_by_name!(name), do: Repo.get_by!(Horse, name: name)

  def list_horses(filters \\ []) do
    Horse
    |> where(^filters)
    |> order_by(:name)
    |> Repo.all()
  end

  @doc "Insert a horse, or update the given fields of an existing one by name."
  def upsert_horse(name, attrs \\ %{}) do
    case get_horse_by_name(name) do
      nil -> %Horse{} |> Horse.changeset(Map.put(attrs, :name, name)) |> Repo.insert()
      horse -> horse |> Horse.changeset(attrs) |> Repo.update()
    end
  end

  def update_horse(%Horse{} = horse, attrs), do: horse |> Horse.changeset(attrs) |> Repo.update()

  @doc """
  Rename a horse (the game allows renames). Height references that use the
  old name follow it.
  """
  def rename_horse(old_name, new_name) do
    Repo.transact(fn ->
      with %Horse{} = horse <- get_horse_by_name(old_name) || {:error, :not_found},
           {:ok, horse} <- update_horse(horse, %{name: new_name}) do
        from(o in Observation, where: o.height_reference == ^old_name)
        |> Repo.update_all(set: [height_reference: new_name])

        {:ok, horse}
      end
    end)
  end

  def genome_hash_exists?(hash),
    do: Repo.exists?(from g in Genome, where: g.content_hash == ^hash)

  def genome_hash_exists?(horse_id, hash),
    do: Repo.exists?(from g in Genome, where: g.horse_id == ^horse_id and g.content_hash == ^hash)

  def list_genomes(horse_id),
    do: Repo.all(from g in Genome, where: g.horse_id == ^horse_id, order_by: [asc: g.id])

  @doc """
  All snapshots of a horse merged into one states string: later snapshots
  only fill unknown positions (known positions never change). nil when the
  horse has no snapshot.
  """
  def current_states(horse_id) do
    case list_genomes(horse_id) do
      [] -> nil
      [first | rest] -> Enum.reduce(rest, first.states, &G.merge(&2, &1.states))
    end
  end

  @doc """
  Add a snapshot. Refused with `{:error, {:conflict, indices}}` when a known
  position disagrees with what is already recorded for the horse.
  """
  def add_genome(%Horse{} = horse, attrs) do
    states = Map.fetch!(attrs, :states)

    case current_states(horse.id) do
      nil ->
        :ok

      current ->
        if G.compatible?(current, states),
          do: :ok,
          else: {:conflict, G.conflicts(current, states)}
    end
    |> case do
      :ok ->
        attrs =
          Map.merge(attrs, %{
            horse_id: horse.id,
            species: horse.species,
            unknown_count: G.unknown_count(states)
          })

        %Genome{} |> Genome.changeset(attrs) |> Repo.insert()

      {:conflict, indices} ->
        {:error, {:conflict, indices}}
    end
  end

  @doc "Horses (other than `except_id`) whose merged genome equals `states` exactly."
  def horses_with_states(states, except_id \\ nil) do
    from(g in Genome, distinct: true, select: g.horse_id)
    |> then(fn q -> if except_id, do: where(q, [g], g.horse_id != ^except_id), else: q end)
    |> Repo.all()
    |> Enum.filter(&(current_states(&1) == states))
    |> then(&Repo.all(from h in Horse, where: h.id in ^&1))
  end

  def get_observation(horse_id), do: Repo.get_by(Observation, horse_id: horse_id)

  def upsert_observation(horse_id, attrs) do
    (get_observation(horse_id) || %Observation{horse_id: horse_id})
    |> Observation.changeset(attrs)
    |> Repo.insert_or_update()
  end
end

defmodule Gorgon.Registry.Horse do
  use Ecto.Schema
  import Ecto.Changeset

  @statuses ~w(candidate active flagged released)
  @sexes ~w(male female)
  @origins ~w(wild bred)
  @parentage_sources ~w(record suggested pregnancy)

  schema "horses" do
    field :name, :string
    field :species, :string, default: "Horse"
    field :sex, :string
    field :origin, :string
    field :status, :string, default: "active"
    field :released_on, :date
    field :parentage_source, :string
    field :notes, :string
    belongs_to :sire, __MODULE__
    belongs_to :dam, __MODULE__
    has_many :genomes, Gorgon.Registry.Genome
    has_one :observation, Gorgon.Registry.Observation
    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  def changeset(horse, attrs) do
    horse
    |> cast(attrs, [
      :name,
      :species,
      :sex,
      :origin,
      :status,
      :released_on,
      :sire_id,
      :dam_id,
      :parentage_source,
      :notes
    ])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name, :species, :status])
    |> validate_inclusion(:status, @statuses)
    |> validate_inclusion(:sex, @sexes)
    |> validate_inclusion(:origin, @origins)
    |> validate_inclusion(:parentage_source, @parentage_sources)
    |> unique_constraint(:name)
  end
end

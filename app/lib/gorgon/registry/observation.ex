defmodule Gorgon.Registry.Observation do
  @moduledoc "What the game showed for a horse. Stats are fixed at birth."
  use Ecto.Schema
  import Ecto.Changeset

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a
  @fields [
            :breed_shown,
            :height_relation,
            :height_reference,
            :coat,
            :markings,
            :mane,
            :effects,
            :notes,
            :source
          ] ++ @stats

  schema "observations" do
    belongs_to :horse, Gorgon.Registry.Horse
    field :breed_shown, :string
    for stat <- @stats, do: field(stat, :integer)
    field :height_relation, :string
    field :height_reference, :string
    field :coat, :string
    field :markings, :string
    field :mane, :string
    field :effects, :string
    field :notes, :string
    field :source, :string
    timestamps(type: :utc_datetime)
  end

  def stats, do: @stats

  def changeset(obs, attrs) do
    obs
    |> cast(attrs, [:horse_id | @fields], empty_values: [""])
    |> validate_required([:horse_id])
    |> then(fn cs ->
      Enum.reduce(
        @stats,
        cs,
        &validate_number(&2, &1, greater_than_or_equal_to: 0, less_than_or_equal_to: 100)
      )
    end)
    |> unique_constraint(:horse_id)
  end
end

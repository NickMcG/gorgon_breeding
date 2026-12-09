defmodule Gorgon.Registry.Mating do
  @moduledoc """
  One mating attempt, or a pair checked in game without mating. `result` is
  `foal`, `none` (failed), `pending` (outcome not known yet), `pregnant`
  (succeeded, foal not born yet: the mare is unavailable) or `checked`. The chances are what the
  game showed, when recorded.
  """
  use Ecto.Schema

  @results ~w(foal none pending pregnant checked)

  schema "matings" do
    belongs_to :sire, Gorgon.Registry.Horse
    belongs_to :dam, Gorgon.Registry.Horse
    belongs_to :foal, Gorgon.Registry.Horse
    field :mated_on, :date
    field :result, :string
    field :success_chance, :float
    field :male_chance, :float
    field :notes, :string
    # Local time the mating started (matings.csv `started_at`); nil on older rows.
    field :started_at, :naive_datetime
    field :source, :string, default: "csv"
    timestamps(type: :utc_datetime)
  end

  def results, do: @results
end

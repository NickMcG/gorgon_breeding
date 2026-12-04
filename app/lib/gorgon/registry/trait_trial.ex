defmodule Gorgon.Registry.TraitTrial do
  @moduledoc "A known outcome for a searched trait (horns first)."
  use Ecto.Schema

  schema "trait_trials" do
    field :species, :string
    field :trait, :string
    belongs_to :horse, Gorgon.Registry.Horse
    belongs_to :genome, Gorgon.Registry.Genome
    field :present, :boolean
    field :source, :string
    field :notes, :string
    timestamps(type: :utc_datetime, updated_at: false)
  end
end

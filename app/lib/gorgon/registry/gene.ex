defmodule Gorgon.Registry.Gene do
  @moduledoc "One row per genome position, from the species' gene definition JSON."
  use Ecto.Schema

  schema "genes" do
    field :species, :string
    field :coord, :string
    field :position, :integer
    field :chromosome, :integer
    field :chromosome_position, :integer
    field :effect_dominant, :string
    field :effect_recessive, :string
    field :appearance, :string
    field :breed, :string
    field :notes, :string
  end
end

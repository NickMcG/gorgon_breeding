defmodule Gorgon.Registry.Breed do
  use Ecto.Schema

  schema "breeds" do
    field :species, :string
    field :name, :string
    field :switch_chromosome, :integer
    field :priority, :integer
    field :threshold, :integer
  end
end

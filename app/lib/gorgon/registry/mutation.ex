defmodule Gorgon.Registry.Mutation do
  @moduledoc "A position a foal could not have inherited from its recorded parents."
  use Ecto.Schema

  schema "mutations" do
    belongs_to :horse, Gorgon.Registry.Horse
    field :position, :integer
    field :coord, :string
    field :status, :string, default: "suspected"
    field :notes, :string
    timestamps(type: :utc_datetime)
  end
end

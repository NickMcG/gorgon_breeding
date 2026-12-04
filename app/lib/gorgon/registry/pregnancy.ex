defmodule Gorgon.Registry.Pregnancy do
  use Ecto.Schema

  schema "pregnancies" do
    belongs_to :mare, Gorgon.Registry.Horse
    belongs_to :sire, Gorgon.Registry.Horse
    belongs_to :foal, Gorgon.Registry.Horse
    field :bred_on, :date
    field :due_on, :date
    field :status, :string, default: "pregnant"
    timestamps(type: :utc_datetime)
  end
end

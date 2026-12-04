defmodule Gorgon.Registry.ModelFit do
  @moduledoc "A versioned fitted model (stat formula first). One active per species and kind."
  use Ecto.Schema

  schema "model_fits" do
    field :species, :string
    field :kind, :string
    field :version, :string
    field :fitted_on, :date
    field :sample_size, :integer
    field :values, :integer
    field :error, :float
    field :params, :map
    field :active, :boolean, default: false
    field :notes, :string
    timestamps(type: :utc_datetime)
  end
end

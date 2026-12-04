defmodule Gorgon.Registry.Prediction do
  @moduledoc """
  A saved pairing prediction. `result` is the prediction as made; `outcome`
  is filled in once the foal is imported, comparing guess with reality.
  """
  use Ecto.Schema

  schema "predictions" do
    belongs_to :sire, Gorgon.Registry.Horse
    belongs_to :dam, Gorgon.Registry.Horse
    belongs_to :model_fit, Gorgon.Registry.ModelFit
    belongs_to :foal, Gorgon.Registry.Horse
    field :result, :map
    field :outcome, :map
    field :validated_at, :utc_datetime
    timestamps(type: :utc_datetime)
  end
end

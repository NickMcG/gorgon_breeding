defmodule Gorgon.Registry.Screenshot do
  @moduledoc """
  A screenshot the importer has looked at. Stable-preview shots (`kind`
  "preview") carry the horse's silhouette measurements, its size relative to
  the reference horse's shot in the same session, what was read from the
  panel, and `flags` (low-confidence reasons; a flagged file is never moved
  to the Trash). Other shots (`kind` "other") are recorded only so they are
  not scanned again.
  """
  use Ecto.Schema

  schema "screenshots" do
    field :file_name, :string
    field :taken_at, :utc_datetime
    field :kind, :string
    belongs_to :horse, Gorgon.Registry.Horse
    field :background, :string
    field :panel, :map
    field :silhouette, :map
    field :width, :integer
    field :height, :integer
    field :reference_width, :float
    field :relative_width, :float
    field :relative_height, :float
    field :text, :map
    field :flags, {:array, :string}, default: []
    field :notes, {:array, :string}, default: []
    field :crop_path, :string
    field :mask_path, :string
    field :trashed, :boolean, default: false
    # Overlay inbox: nil (imported by the mix task), "pending", "kept", "dismissed".
    field :review, :string
    timestamps(type: :utc_datetime)
  end
end

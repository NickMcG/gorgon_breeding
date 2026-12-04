defmodule Gorgon.Repo.Migrations.CreateScreenshots do
  use Ecto.Migration

  # Every file in the game's Screenshots folder the importer has looked at:
  # stable-preview shots with their measurements, and other shots (kind
  # "other") only so they are not scanned again.
  def change do
    create table(:screenshots) do
      add :file_name, :string, null: false
      add :taken_at, :utc_datetime
      add :kind, :string, null: false
      add :horse_id, references(:horses, on_delete: :nilify_all)
      add :background, :string
      add :panel, :map
      add :silhouette, :map
      add :width, :integer
      add :height, :integer
      add :reference_width, :float
      add :relative_width, :float
      add :relative_height, :float
      add :text, :map
      add :flags, {:array, :string}, null: false, default: []
      add :notes, {:array, :string}, null: false, default: []
      add :crop_path, :string
      add :mask_path, :string
      add :trashed, :boolean, null: false, default: false
      timestamps(type: :utc_datetime)
    end

    create unique_index(:screenshots, [:file_name])
    create index(:screenshots, [:horse_id])
  end
end

defmodule Gorgon.Repo.Migrations.CreateEngineTables do
  use Ecto.Migration

  def change do
    create table(:model_fits) do
      add :species, :string, null: false
      add :kind, :string, null: false
      add :version, :string, null: false
      add :fitted_on, :date
      add :sample_size, :integer
      add :values, :integer
      add :error, :float
      add :params, :map, null: false
      add :active, :boolean, null: false, default: false
      add :notes, :text
      timestamps(type: :utc_datetime)
    end

    create unique_index(:model_fits, [:species, :kind, :version])

    create table(:mutations) do
      add :horse_id, references(:horses, on_delete: :delete_all), null: false
      add :position, :integer, null: false
      add :coord, :string, null: false
      add :status, :string, null: false, default: "suspected"
      add :notes, :text
      timestamps(type: :utc_datetime)
    end

    create unique_index(:mutations, [:horse_id, :position])

    create table(:predictions) do
      add :sire_id, references(:horses, on_delete: :delete_all), null: false
      add :dam_id, references(:horses, on_delete: :delete_all), null: false
      add :model_fit_id, references(:model_fits, on_delete: :nilify_all)
      add :result, :map, null: false
      add :foal_id, references(:horses, on_delete: :nilify_all)
      add :outcome, :map
      add :validated_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create index(:predictions, [:sire_id, :dam_id])
    create unique_index(:predictions, [:foal_id])
  end
end

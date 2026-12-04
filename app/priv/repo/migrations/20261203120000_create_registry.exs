defmodule Gorgon.Repo.Migrations.CreateRegistry do
  use Ecto.Migration

  def change do
    create table(:horses) do
      add :name, :string, null: false
      add :species, :string, null: false, default: "Horse"
      add :sex, :string
      add :origin, :string
      add :status, :string, null: false, default: "active"
      add :released_on, :date
      add :sire_id, references(:horses, on_delete: :nilify_all)
      add :dam_id, references(:horses, on_delete: :nilify_all)
      add :parentage_source, :string
      add :notes, :text
      timestamps(type: :utc_datetime)
    end

    create unique_index(:horses, [:name])

    create table(:genomes) do
      add :horse_id, references(:horses, on_delete: :delete_all), null: false
      add :species, :string, null: false
      add :states, :string, null: false
      add :unknown_count, :integer, null: false
      add :source, :string, null: false
      add :source_path, :string
      add :raw_text, :text, null: false
      add :content_hash, :string, null: false
      add :character, :string
      add :format, :string
      add :captured_at, :utc_datetime
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:genomes, [:horse_id])
    create unique_index(:genomes, [:horse_id, :content_hash])
    create index(:genomes, [:content_hash])

    create table(:observations) do
      add :horse_id, references(:horses, on_delete: :delete_all), null: false
      add :breed_shown, :string

      for stat <-
            ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a do
        add stat, :integer
      end

      add :height_relation, :string
      add :height_reference, :string
      add :coat, :string
      add :markings, :text
      add :mane, :string
      add :effects, :string
      add :notes, :text
      add :source, :string
      timestamps(type: :utc_datetime)
    end

    create unique_index(:observations, [:horse_id])

    create table(:genes) do
      add :species, :string, null: false
      add :coord, :string, null: false
      add :position, :integer, null: false
      add :chromosome, :integer, null: false
      add :chromosome_position, :integer, null: false
      add :effect_dominant, :string
      add :effect_recessive, :string
      add :appearance, :string
      add :breed, :string
      add :notes, :text
    end

    create unique_index(:genes, [:species, :coord])
    create unique_index(:genes, [:species, :position])

    create table(:breeds) do
      add :species, :string, null: false
      add :name, :string, null: false
      add :switch_chromosome, :integer, null: false
      add :priority, :integer
      add :threshold, :integer
    end

    create unique_index(:breeds, [:species, :name])

    create table(:trait_trials) do
      add :species, :string, null: false
      add :trait, :string, null: false
      add :horse_id, references(:horses, on_delete: :delete_all), null: false
      add :genome_id, references(:genomes, on_delete: :delete_all)
      add :present, :boolean, null: false
      add :source, :string, null: false
      add :notes, :text
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:trait_trials, [:trait, :genome_id])

    create table(:pregnancies) do
      add :mare_id, references(:horses, on_delete: :delete_all), null: false
      add :sire_id, references(:horses, on_delete: :delete_all), null: false
      add :bred_on, :date, null: false
      add :due_on, :date
      add :status, :string, null: false, default: "pregnant"
      add :foal_id, references(:horses, on_delete: :nilify_all)
      timestamps(type: :utc_datetime)
    end

    create index(:pregnancies, [:mare_id])
  end
end

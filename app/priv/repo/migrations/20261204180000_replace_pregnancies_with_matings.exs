defmodule Gorgon.Repo.Migrations.ReplacePregnanciesWithMatings do
  use Ecto.Migration

  # `pregnancies` was never used and required both parents; the mating log
  # has attempts where the game shows only one parent.
  def change do
    drop table(:pregnancies)

    create table(:matings) do
      add :sire_id, references(:horses, on_delete: :nilify_all)
      add :dam_id, references(:horses, on_delete: :nilify_all)
      add :foal_id, references(:horses, on_delete: :nilify_all)
      add :mated_on, :date, null: false
      add :result, :string, null: false
      add :success_chance, :float
      add :male_chance, :float
      add :notes, :string
      add :source, :string, null: false, default: "csv"
      timestamps(type: :utc_datetime)
    end

    create index(:matings, [:sire_id, :dam_id])
  end
end

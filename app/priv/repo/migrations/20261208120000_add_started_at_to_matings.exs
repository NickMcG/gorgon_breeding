defmodule Gorgon.Repo.Migrations.AddStartedAtToMatings do
  use Ecto.Migration

  # Local date and time the mating started (for countdowns); blank on older rows.
  def change do
    alter table(:matings) do
      add :started_at, :naive_datetime
    end
  end
end

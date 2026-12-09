defmodule Gorgon.Repo.Migrations.AddReviewToScreenshots do
  use Ecto.Migration

  # Overlay inbox: nil = imported by `mix gorgon.screenshots` (no review);
  # "pending", "kept" or "dismissed" for shots the watcher imported.
  def change do
    alter table(:screenshots) do
      add :review, :string
    end
  end
end

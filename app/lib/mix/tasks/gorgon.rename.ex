defmodule Mix.Tasks.Gorgon.Rename do
  @shortdoc "Rename a horse after renaming it in game"
  @moduledoc """
      mix gorgon.rename "Old Name" "New Name"
  """
  use Mix.Task

  require Logger

  @impl true
  def run([old_name, new_name]) do
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    case Gorgon.Registry.rename_horse(old_name, new_name) do
      {:ok, horse} -> Mix.shell().info("renamed #{old_name} -> #{horse.name}")
      {:error, :not_found} -> Mix.raise("no horse named #{inspect(old_name)}")
      {:error, %Ecto.Changeset{} = cs} -> Mix.raise("could not rename: #{inspect(cs.errors)}")
    end
  end

  def run(_), do: Mix.raise(~s|usage: mix gorgon.rename "Old Name" "New Name"|)
end

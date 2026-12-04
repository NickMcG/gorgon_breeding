defmodule Gorgon.Species do
  @moduledoc """
  A species profile holds everything species-specific, so the core never
  checks which species it is handling. Horses are the only profile so far.
  """

  alias Gorgon.Genetics.Layout

  @type breed :: %{
          name: String.t(),
          switch_chromosome: pos_integer(),
          chromosomes: [pos_integer()],
          priority: pos_integer() | nil,
          threshold: pos_integer() | nil
        }

  @doc "The export's `Genome=` value."
  @callback name() :: String.t()
  @callback layout() :: Layout.t()
  @callback breeds() :: [breed()]
  @callback stats() :: [atom()]
  @doc "Directory of gene definition JSON files."
  @callback genes_dir() :: Path.t()
  @doc "Directory of seed model fits (JSON)."
  @callback model_fits_dir() :: Path.t()
  @doc "Named position sets, as global indices in a fixed order."
  @callback region(atom()) :: [non_neg_integer()]
  @doc "Chromosomes active in every individual (stats count here plus the active breed's)."
  @callback universal_chromosomes() :: [pos_integer()]
  @doc """
  Named position blocks a searched trait can depend on, for an individual of
  `breed_name` (nil when its breed is unknown). The trait pattern finder
  only tests rules on these positions.
  """
  @callback trait_blocks(trait :: String.t(), breed_name :: String.t() | nil) ::
              %{String.t() => [non_neg_integer()]}
  @doc "Whether a mixed (x) position expresses its dominant effect."
  @callback mixed_expresses_dominant?() :: boolean()

  @profiles [Gorgon.Species.Horse]

  def all, do: @profiles

  def for_genome(name) do
    case Enum.find(@profiles, &(&1.name() == name)) do
      nil -> {:error, {:unknown_species, name}}
      profile -> {:ok, profile}
    end
  end
end

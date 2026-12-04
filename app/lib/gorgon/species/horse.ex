defmodule Gorgon.Species.Horse do
  @moduledoc """
  Horse profile. Layout and breed cycles are verified against Nick's exports:
  CR 1-8 universal (CR 4 unused), then ten breed cycles of four chromosomes
  (switch 20 + 28 + 42 + 42 positions), 1,576 positions in all.
  """

  @behaviour Gorgon.Species

  alias Gorgon.Genetics.Layout

  @universal [24, 44, 48, 16, 24, 40, 40, 20]
  @cycle [20, 28, 42, 42]

  # Switch chromosome order. Priority/threshold are only known for
  # Standardbred (checked first, 12 of 20 D-or-x; fits all 33 labelled horses).
  # Statehelm is likely second with 15-17 (unverified), so it stays nil here.
  @breeds [
    {"Standardbred", 1, 12},
    {"Kurbone", nil, nil},
    {"Ilmarian", nil, nil},
    {"Plateau Pony", nil, nil},
    {"Satincoat", nil, nil},
    {"Statehelm", nil, nil},
    {"Blanketed", nil, nil},
    {"Leopard", nil, nil},
    {"Paint", nil, nil},
    {"Calico", nil, nil}
  ]

  @layout Layout.new(@universal ++ List.flatten(List.duplicate(@cycle, length(@breeds))))

  @impl true
  def name, do: "Horse"

  @impl true
  def layout, do: @layout

  @impl true
  def breeds do
    @breeds
    |> Enum.with_index()
    |> Enum.map(fn {{name, priority, threshold}, i} ->
      switch = length(@universal) + 1 + 4 * i

      %{
        name: name,
        switch_chromosome: switch,
        chromosomes: Enum.to_list(switch..(switch + 3)),
        priority: priority,
        threshold: threshold
      }
    end)
  end

  def breed(name), do: Enum.find(breeds(), &(&1.name == name))

  @impl true
  def stats,
    do: [
      :temperament,
      :toughness,
      :ruggedness,
      :enthusiasm,
      :friendliness,
      :intelligence,
      :virility
    ]

  @impl true
  def universal_chromosomes, do: Enum.to_list(1..length(@universal))

  # Verified: mixed genes express their dominant effect (stats and breed switches).
  @impl true
  def mixed_expresses_dominant?, do: true

  @impl true
  def genes_dir, do: Application.app_dir(:gorgon, "priv/species/horse/genes")

  @impl true
  def model_fits_dir, do: Application.app_dir(:gorgon, "priv/species/horse/model_fits")

  @doc """
  Regions:

    * `:horn` - CR 8 then positions 29-42 of each breed's 4th chromosome, in
      breed order (the 160-character layout of Nick's horn_combos.csv)
    * `:scale` - CR 3 then positions 1-28 of each breed's 4th chromosome
    * `{:switch, breed}` - the breed's switch chromosome
  """
  @impl true
  def region(:horn),
    do:
      Layout.range(@layout, 8) ++
        Enum.flat_map(breeds(), &Layout.range(@layout, fourth(&1), 29, 42))

  def region(:scale),
    do:
      Layout.range(@layout, 3) ++
        Enum.flat_map(breeds(), &Layout.range(@layout, fourth(&1), 1, 28))

  def region({:switch, breed_name}),
    do: Layout.range(@layout, breed(breed_name).switch_chromosome)

  @doc """
  Headgear: horns, antlers, or either (`headgear`). Hypothesis, from the
  gene table's "Horn" appearance genes: CR 8 in every horse, plus positions
  29-42 of the active breed's 4th chromosome. Nick has seen different
  headgear on different breeds, so each breed's block may encode its own.
  """
  @impl true
  def trait_blocks(trait, breed_name) when trait in ["horn", "antler", "headgear"] do
    cr8 = %{"CR 8" => Layout.range(@layout, 8)}

    case breed_name && breed(breed_name) do
      nil -> cr8
      b -> Map.put(cr8, "#{b.name} horn", Layout.range(@layout, fourth(b), 29, 42))
    end
  end

  def trait_blocks(_trait, _breed), do: %{}

  defp fourth(%{chromosomes: [_, _, _, c]}), do: c
end

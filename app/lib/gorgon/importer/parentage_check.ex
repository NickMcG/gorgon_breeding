defmodule Gorgon.Importer.ParentageCheck do
  @moduledoc """
  After import: verifies recorded parents against genomes, and suggests the
  zero-conflict pair for horses without recorded parents. Suggestions are
  reported, never written; Nick confirms them.

  A foal with 1-3 positions its recorded parents can't produce gets those
  positions saved as suspected mutations (the game's red marker shows only
  on the first horse). More conflicts are reported as probably wrong parents.
  """

  alias Gorgon.Genetics.{Genome, Parentage}
  alias Gorgon.Importer.Report
  alias Gorgon.Genetics.Layout
  alias Gorgon.Registry
  alias Gorgon.Registry.Mutation
  alias Gorgon.Repo

  # More conflicts than this means wrong parents, not mutations.
  @max_mutations 3

  def max_mutations, do: @max_mutations

  def run(report \\ Report.new()) do
    horses = Registry.list_horses()
    by_id = Map.new(horses, &{&1.id, &1})

    states =
      for h <- horses,
          s = Registry.current_states(h.id),
          s && Genome.complete?(s),
          into: %{},
          do: {h.id, s}

    sires = for h <- horses, h.sex == "male", Map.has_key?(states, h.id), do: {h.id, states[h.id]}

    dams =
      for h <- horses, h.sex == "female", Map.has_key?(states, h.id), do: {h.id, states[h.id]}

    {checked, suggestions, report} =
      Enum.reduce(horses, {[], [], report}, fn h, {checked, sugg, report} ->
        child = states[h.id]

        cond do
          is_nil(child) ->
            {checked, sugg, report}

          h.sire_id && h.dam_id && states[h.sire_id] && states[h.dam_id] ->
            n = Parentage.conflict_count(child, states[h.sire_id], states[h.dam_id])

            entry = %{
              child: h.name,
              sire: by_id[h.sire_id].name,
              dam: by_id[h.dam_id].name,
              conflicts: n
            }

            report =
              cond do
                n == 0 ->
                  Report.count(report, :parents_confirmed)

                n <= @max_mutations ->
                  conflicts = Parentage.conflicts(child, states[h.sire_id], states[h.dam_id])
                  coords = record_mutations(h, conflicts)

                  report
                  |> Report.count(:suspected_mutations, n)
                  |> Report.warn(
                    "#{h.name}: suspected mutation at #{Enum.join(coords, ", ")} " <>
                      "(parents #{entry.sire} x #{entry.dam} can't produce it)"
                  )

                true ->
                  Report.warn(
                    report,
                    "#{h.name}: #{n} conflicts with recorded parents #{entry.sire} x #{entry.dam}; parents are probably wrong"
                  )
              end

            {[entry | checked], sugg, report}

          is_nil(h.sire_id) and is_nil(h.dam_id) ->
            pairs = Parentage.suggest({h.id, child}, sires, dams)

            report =
              Enum.reduce(pairs, report, fn {s, d}, r ->
                Report.info(
                  r,
                  "#{h.name}: suggested parents #{by_id[s].name} x #{by_id[d].name} (0 conflicts)"
                )
              end)

            named =
              Enum.map(pairs, fn {s, d} ->
                %{child: h.name, sire: by_id[s].name, dam: by_id[d].name}
              end)

            {checked, named ++ sugg, report}

          true ->
            {checked, sugg, report}
        end
      end)

    report
    |> Report.put_data(:parents_checked, Enum.reverse(checked))
    |> Report.put_data(:parent_suggestions, Enum.reverse(suggestions))
  end

  defp record_mutations(horse, indices) do
    layout = Gorgon.Species.Horse.layout()

    for i <- indices do
      coord = Layout.coord_of_index(layout, i)

      Repo.insert!(%Mutation{horse_id: horse.id, position: i, coord: coord},
        on_conflict: :nothing,
        conflict_target: [:horse_id, :position]
      )

      coord
    end
  end
end

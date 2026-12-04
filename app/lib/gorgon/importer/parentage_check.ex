defmodule Gorgon.Importer.ParentageCheck do
  @moduledoc """
  After import: verifies recorded parents against genomes, and suggests the
  zero-conflict pair for horses without recorded parents. Suggestions are
  reported, never written; Nick confirms them.
  """

  alias Gorgon.Genetics.{Genome, Parentage}
  alias Gorgon.Importer.Report
  alias Gorgon.Registry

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
              if n == 0,
                do: Report.count(report, :parents_confirmed),
                else:
                  Report.warn(
                    report,
                    "#{h.name}: #{n} conflicts with recorded parents #{entry.sire} x #{entry.dam} (mutation or data error?)"
                  )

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
end

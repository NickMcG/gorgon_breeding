defmodule Mix.Tasks.Gorgon.Fold do
  @shortdoc "Plan a fold-in: bring a horse's unique alleles into the clarified line"
  @moduledoc """
      mix gorgon.fold NAME [--alleles 01A2,03B4] [--trials N] [--gens N]
      mix gorgon.fold --wild ID [--sex female|male] [...]

  Simulates back-crossing the donor's wanted alleles that no other active
  horse carries (or `--alleles`, coordinates) into the clarified line
  (`Gorgon.Engine.Fold`): per generation the foals needed until a kept
  carrier, the days, the carrier's predicted score, and the share of trials
  done; then the carrier x carrier step for recessive alleles. Shown with
  today's stable and, when one sex has no clarified horse, with a
  hypothetical copy of the best one. Same as the overlay's Fold-in page.
  """
  use Mix.Task

  require Logger

  alias Gorgon.Engine
  alias Gorgon.Genetics.Layout

  @profile Gorgon.Species.Horse

  @impl true
  def run(args) do
    {opts, rest, invalid} =
      OptionParser.parse(args,
        strict: [wild: :string, sex: :string, alleles: :string, trials: :integer, gens: :integer]
      )

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    donor =
      case {opts[:wild], rest} do
        {nil, [name]} ->
          {:horse, resolve(name)}

        {id, []} when is_binary(id) ->
          e = Gorgon.Overlay.Wild.get(id) || Mix.raise("no wild candidate #{id}")
          {:genome, e.name, e.states, opts[:sex] || e.sex}

        _ ->
          Mix.raise("usage: mix gorgon.fold NAME | --wild ID")
      end

    alleles = opts[:alleles] && parse_alleles(opts[:alleles])

    case Engine.fold(donor,
           alleles: alleles,
           trials: opts[:trials],
           max_gens: opts[:gens]
         ) do
      {:ok, r} -> print(r)
      {:error, e} -> Mix.raise("cannot plan: #{inspect(e)}")
    end
  end

  # Exact name, else the one active horse whose name ends with " NAME"
  # (`197`, `02B1`, `Bl Male`).
  defp resolve(name) do
    horses = Gorgon.Registry.list_horses(status: "active")

    if Enum.any?(horses, &(&1.name == name)) do
      name
    else
      case Enum.filter(horses, &String.ends_with?(&1.name, " " <> name)) do
        [h] -> h.name
        [] -> Mix.raise("no active horse named #{inspect(name)}")
        hs -> Mix.raise("#{inspect(name)} matches #{Enum.map_join(hs, ", ", & &1.name)}")
      end
    end
  end

  defp parse_alleles(s) do
    {:ok, t} = Engine.target()

    for c <- String.split(s, ",", trim: true) do
      case Layout.index_of_coord(@profile.layout(), String.trim(c)) do
        {:ok, i} -> {i, t.target.want[i] || Mix.raise("#{c} is not a wanted position")}
        _ -> Mix.raise("bad coordinate #{c}")
      end
    end
  end

  defp info(msg), do: Mix.shell().info(msg)

  defp print(r) do
    info("Fold-in from #{r.donor.name} (#{r.donor.sex}); model #{r.model.version}")
    info("Alleles: #{GorgonWeb.Fmt.alleles(r.alleles, r.target)}")
    scenario("With today's stable", r.today)
    if r.clarified, do: scenario("With a hypothetical #{r.clarified.hypothetical}", r.clarified)
  end

  defp scenario(title, s) do
    info(
      "\n#{title}: keep #{Enum.join(s.keep, " and ")} carriers; first mating with #{s.first_partner}"
    )

    info(
      "  done within #{length(s.gens)} generations: #{pct(s.p_done)}" <>
        if(s.days,
          do:
            "; median #{round(s.days.p50)} days (10-90%: #{round(s.days.p10)}-#{round(s.days.p90)})",
          else: ""
        )
    )

    info("  gen  foals  days  score  breed  done")

    for g <- s.gens do
      info(
        "  #{pad(g.gen, 3)}  #{pad(f1(g.foals), 5)}  #{pad(n(g.days), 4)}  #{pad(n(g.score), 5)}  " <>
          "#{pad(pct(g.p_breed), 5)}  #{pct(g.done_by)}"
      )
    end

    if c = s.intercross do
      info(
        "  then carrier x carrier: ~#{f1(c.sibling_foals)} foals for a second carrier, " <>
          "~#{f1(c.foals)} for one showing the recessive(s); #{n(c.days)} days, score #{n(c.score)}"
      )
    end
  end

  defp pad(x, w), do: String.pad_leading(to_string(x), w)
  defp pct(nil), do: "-"
  defp pct(p), do: "#{round(p * 100)}%"
  defp n(nil), do: "-"
  defp n(x), do: round(x)
  defp f1(nil), do: "-"
  defp f1(x), do: :erlang.float_to_binary(x / 1, decimals: 1)
end

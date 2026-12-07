defmodule Mix.Tasks.Gorgon.Target do
  @shortdoc "Show the target genome and how close each horse is"
  @moduledoc """
      mix gorgon.target [--breed NAME] [--assume COORD=D|R ...] [--positions]

  The genome that maximises the score (every stat capped at 100, Intelligence
  weighted 0.1) for the breed (default Standardbred) under the active stat
  and breed fits:

    * per stat: the ceiling the ideal genome reaches, how many plus positions
      are needed for 100, the surplus that could be given up, and the
      ceiling reachable with alleles somebody in the stable carries
    * breed constraints: the breed's own switch, and every breed that may be
      checked before it
    * wanted alleles nobody in the stable carries (need an outside horse)
    * every active horse: score, and wanted positions shown now / fixed

  `--assume 08B2=R` fixes a position (what-if, e.g. a horn hypothesis) and
  shows what it costs. Repeat for several. `--positions` lists every wanted
  position.
  """
  use Mix.Task

  require Logger

  alias Gorgon.Engine
  alias Gorgon.Genetics.Layout

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a

  @impl true
  def run(args) do
    {opts, _, invalid} =
      OptionParser.parse(args, strict: [breed: :string, assume: :keep, positions: :boolean])

    if invalid != [], do: Mix.raise("unknown options: #{inspect(invalid)}")
    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    profile = Gorgon.Species.Horse
    layout = profile.layout()
    assume = for {:assume, a} <- opts, do: parse_assume(layout, a)
    breed = opts[:breed] || "Standardbred"

    case Engine.target(breed, assume: assume) do
      {:ok, r} -> print(r, layout, opts)
      {:error, e} -> Mix.raise("cannot solve: #{inspect(e)}")
    end
  end

  defp parse_assume(layout, a) do
    with [coord, state] <- String.split(a, "="),
         {:ok, i} <- Layout.index_of_coord(layout, String.trim(coord)),
         {:ok, want} <- want(String.upcase(String.trim(state))) do
      {i, want}
    else
      _ -> Mix.raise("bad --assume #{inspect(a)}; use e.g. 08B2=R or 12H4=D")
    end
  end

  defp want("D"), do: {:ok, :expressed}
  defp want("R"), do: {:ok, :recessive}
  defp want(_), do: :error

  defp info(msg), do: Mix.shell().info(msg)

  defp print(%{target: t, model: fit, horses: horses, availability: av}, layout, opts) do
    info("Target: #{t.breed}, all stats 100 (Intelligence weighted 0.1)  [model: #{fit.version}]")
    info("")

    info(
      "Per stat (ideal = every wanted position in place; stable = only alleles someone carries):"
    )

    info(
      "  stat          base  pts/gene  plus  needed  surplus   ideal  stable  (stable surplus)"
    )

    for stat <- @stats, s = t.stats[stat], s do
      r = av.reachable[stat]

      info(
        "  #{pad(stat, 13)} #{lpad(round(s.base), 4)}  #{lpad(s.weight, 8)}  #{lpad(s.plus, 4)}  " <>
          "#{lpad(s.needed, 6)}  #{lpad(s.surplus, 7)}  #{lpad(round(s.raw), 6)}  #{lpad(round(r.raw), 6)}  (#{r.surplus})"
      )
    end

    info("  (ideal/stable are before the cap of 100; negative surplus = 100 is out of reach)")
    info("")
    info("Breed:")
    {lo, hi} = t.switch.threshold || {nil, nil}

    info(
      "  #{t.breed} switch (#{chrom(layout, t.switch.positions)}): all 20 dominant breeds true; " <>
        "foals need at least #{if lo == hi, do: lo, else: "#{lo}-#{hi}"} showing D or x"
    )

    for {rival, max} <- t.rivals do
      info(
        "  #{rival} may be checked first: keep its switch at #{max} or fewer showing D or x (all R is safest)"
      )
    end

    info("")

    if t.assumed != %{} do
      info("Assumed (what-if):")

      for {i, want} <- Enum.sort(t.assumed) do
        carriers =
          for h <- horses,
              Gorgon.Engine.Target.carries?(want, :binary.at(h.states, i)),
              do: "#{h.horse.name} (#{h.horse.sex || "?"})"

        info(
          "  #{Layout.coord_of_index(layout, i)} #{if want == :expressed, do: "D or x", else: "R"}: " <>
            if(carriers == [],
              do: "no active horse carries it (needs an outside horse)",
              else: "carriers " <> Enum.join(carriers, ", ")
            )
        )
      end

      for stat <- @stats, s = t.stats[stat], u = t.unconstrained[stat], s.raw != u.raw do
        info("  cost: #{stat} ceiling #{round(u.raw)} -> #{round(s.raw)}")
      end

      if Enum.all?(@stats, fn st -> t.stats[st] == t.unconstrained[st] end),
        do: info("  cost: none (no stat effect at these positions)")

      info("")
    end

    missing = av.missing

    info(
      "Wanted alleles no active horse carries: #{length(missing)} of #{length(t.stat_positions) + length(t.switch.positions)}"
    )

    effects = Gorgon.Genetics.GeneTable.effects(Gorgon.Species.Horse)

    missing
    |> Enum.group_by(fn i ->
      # The stat the wanted state adds to, else the one it avoids taking
      # away from ("switch" if the position has no stat effect).
      {dom, rec} = elem(effects, i)

      case {Gorgon.Engine.Target.effect_of(effects, i, t.want[i]), dom, rec} do
        {{stat, _}, _, _} -> stat
        {nil, {stat, _}, _} -> stat
        {nil, nil, {stat, _}} -> stat
        _ -> :switch
      end
    end)
    |> Enum.sort()
    |> Enum.each(fn {stat, is} ->
      info(
        "  #{pad(stat, 13)} #{Enum.map_join(is, " ", &(Layout.coord_of_index(layout, &1) <> want_letter(t.want[&1])))}"
      )
    end)

    info("")

    info(
      "Horses (score = recorded stats; wanted positions shown now / fixed, of #{hd(horses).progress.total}):"
    )

    info("  horse                    sex     breed           score  model   shown  fixed")

    horses
    |> Enum.sort_by(&(-(&1.score || 0)))
    |> Enum.each(fn h ->
      p = h.progress
      breed = (h.observation && h.observation.breed_shown) || "?"

      unknown = if p.unknown > 0, do: "  (#{p.unknown} unknown)", else: ""

      info(
        "  #{pad(h.horse.name, 24)} #{pad(h.horse.sex || "?", 7)} #{pad(breed, 15)} " <>
          "#{lpad(fmt(h.score), 5)}  #{lpad(fmt(h.predicted_score), 5)}  #{lpad(p.met, 5)}  #{lpad(p.fixed, 5)}#{unknown}"
      )
    end)

    best =
      Enum.reduce(t.stats, 0.0, fn
        {_, nil}, acc -> acc
        {st, x}, acc -> acc + Gorgon.Engine.Target.score_weight(st) * min(x.raw, 100)
      end)

    info(
      "  (score: six stats capped at 100 + 0.1 x Intelligence; the target scores #{round(best)})"
    )

    if opts[:positions] do
      info("")
      info("Wanted positions (D = D or x shown, R = recessive):")

      t.want
      |> Enum.sort()
      |> Enum.chunk_by(fn {i, _} -> elem(Layout.locate(layout, i), 0) end)
      |> Enum.each(fn chunk ->
        info(
          "  " <>
            Enum.map_join(chunk, " ", fn {i, w} ->
              Layout.coord_of_index(layout, i) <> want_letter(w)
            end)
        )
      end)
    end
  end

  defp chrom(layout, [i | _]), do: "CR #{elem(Layout.locate(layout, i), 0)}"

  defp want_letter(:expressed), do: "=D"
  defp want_letter(:recessive), do: "=R"

  defp fmt(nil), do: "-"
  defp fmt(x), do: "#{round(x)}"

  defp pad(x, n), do: String.pad_trailing(to_string(x), n)
  defp lpad(x, n), do: String.pad_leading(to_string(x), n)
end

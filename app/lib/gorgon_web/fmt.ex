defmodule GorgonWeb.Fmt do
  @moduledoc "Small formatting helpers for the overlay pages."

  def short(nil), do: "-"
  def short("Baby Horse " <> n), do: n
  def short("Wild Horse " <> n), do: n
  def short(n), do: n

  def num(nil), do: "-"
  def num(x) when is_float(x), do: "#{round(x)}"
  def num(x), do: "#{x}"

  def pct(nil), do: "-"
  def pct(p), do: "#{round(p * 100)}%"

  def chance(nil), do: "-"

  def chance(x),
    do:
      "#{:erlang.float_to_binary(x / 1, decimals: 2) |> String.trim_trailing("0") |> String.trim_trailing(".")}%"

  def clock(nil), do: "-"
  def clock(%NaiveDateTime{} = t), do: Calendar.strftime(t, "%a %H:%M")

  def stat_label(:temperament), do: "Temperament"
  def stat_label(:toughness), do: "Toughness"
  def stat_label(:ruggedness), do: "Ruggedness"
  def stat_label(:enthusiasm), do: "Enthusiasm"
  def stat_label(:friendliness), do: "Friendliness"
  def stat_label(:intelligence), do: "Intelligence"
  def stat_label(:virility), do: "Virility / Fertility"
  def stat_label(s), do: to_string(s)

  @profile Gorgon.Species.Horse

  @doc "A position's coordinate, e.g. `08B2`."
  def allele_coord(i), do: Gorgon.Genetics.Layout.coord_of_index(@profile.layout(), i)

  @doc "Wanted alleles as `01A1 R (Temperament), ...`."
  def alleles(list, target) do
    effects = Gorgon.Genetics.GeneTable.effects(@profile)

    Enum.map_join(list, ", ", fn {i, want} ->
      stat =
        case Gorgon.Engine.Target.effect_of(effects, i, want) do
          {stat, _} -> stat_label(stat)
          nil -> if i in target.switch.positions, do: "#{target.breed} switch", else: "no stat"
        end

      "#{allele_coord(i)} #{if want == :recessive, do: "R", else: "D"} (#{stat})"
    end)
  end
end

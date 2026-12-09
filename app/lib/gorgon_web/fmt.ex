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
end

defmodule Gorgon.Engine.Mating do
  @moduledoc """
  Mating chances the game shows when a pair is picked (verified 2026-12-04:
  12 of 12 readings exact, sires 188 and 223 with six mares):

      success% = 42 + (sire Virility + dam Fertility) / 4
      male%    = 50 + (sire Virility - dam Fertility) / 2

  Fertility is the mare's value of the shared Virility stat. Whether the game
  caps either value at the high end is untested; results are clamped to
  0-100 only as a safeguard.
  """

  def success(virility, fertility), do: clamp(42 + (virility + fertility) / 4)
  def male(virility, fertility), do: clamp(50 + (virility - fertility) / 2)

  @doc "`%{success: %, male: %}`, or nil when either stat is unknown."
  def chances(virility, fertility) when is_number(virility) and is_number(fertility),
    do: %{success: success(virility, fertility), male: male(virility, fertility)}

  def chances(_, _), do: nil

  defp clamp(x), do: x |> max(0.0) |> min(100.0)
end

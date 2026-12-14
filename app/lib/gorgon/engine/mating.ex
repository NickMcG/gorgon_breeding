defmodule Gorgon.Engine.Mating do
  @moduledoc """
  Mating chances the game shows when a pair is picked (V = sire Virility,
  F = dam Fertility, the mare's value of the shared Virility stat):

      success% = base + (V + F) / 4
      male%    = min(80, 50 + (V - F) / 2)

  Verified: 12 of 12 readings exact on 2026-12-04 (base 42, sires 188 and
  223) and 4 of 4 on 2026-12-09 (base 52, sires 223, 226, 227, 228 with 207).
  The base moved +10 between those dates with the slope unchanged. Nick's
  Animal Husbandry skill adds a mating bonus (+7% on 2026-12-09, recently up
  from +6%), which explains at most 1 of the 10; the rest is unexplained.
  On 2026-12-11, after the in-game moon phase changed, 197 x 02B1 read 72.75:
  base 42 again. Hypothesis (supported, not verified): +10 during the new moon.
  The base in use is config `mating_success_base`, a list of
  `{first_date, base}`; a reading uses the latest entry on or before its date.

  The male cap at 80 is verified twice (85.0 and 81.5 both showed 80.00).
  A matching floor at 20 is a guess and is not applied. Success is clamped to
  0-100 only as a safeguard (no cap is verified).
  """

  @male_cap 80.0

  def success(virility, fertility, base \\ base_on(today())),
    do: clamp(base + (virility + fertility) / 4)

  def male(virility, fertility),
    do: (50 + (virility - fertility) / 2) |> clamp() |> min(@male_cap)

  @doc "`%{success: %, male: %}`, or nil when either stat is unknown."
  def chances(virility, fertility, date \\ today())

  def chances(virility, fertility, date) when is_number(virility) and is_number(fertility),
    do: %{success: success(virility, fertility, base_on(date)), male: male(virility, fertility)}

  def chances(_, _, _), do: nil

  @doc "The success base in force on `date` (config `mating_success_base`)."
  def base_on(date) do
    entries =
      :gorgon
      |> Application.get_env(:mating_success_base, [{"2026-12-04", 42}])
      |> Enum.map(fn {d, b} -> {Date.from_iso8601!(d), b} end)
      |> Enum.sort_by(&elem(&1, 0), Date)

    case Enum.filter(entries, fn {d, _} -> Date.compare(d, date) != :gt end) do
      [] -> entries |> hd() |> elem(1)
      past -> past |> List.last() |> elem(1)
    end
  end

  defp today, do: NaiveDateTime.local_now() |> NaiveDateTime.to_date()

  defp clamp(x), do: x |> max(0.0) |> min(100.0)
end

defmodule Gorgon.Engine.Timers do
  @moduledoc """
  Countdowns from the mating log and the game's base times (config
  `mating_minutes`, `gestation_minutes`, `recovery_minutes`; unmodified game
  values, Nick 2026-12-07):

    * a mating keeps both horses busy for `mating` minutes
    * a stallion recovers for `recovery` after a failed or pending attempt,
      and for `sire_success_recovery` after a successful one (pregnant or
      foal; hypothesis from one reading, 2026-12-11)
    * a pregnancy lasts `gestation` after the mating ends; the mare then
      recovers for `recovery`
    * a mare recovers for `recovery` after a failed attempt

  Only rows with `started_at` (local time) get times. Everything here is
  local `NaiveDateTime`, like the game clock Nick reads.
  """

  @open ~w(pending pregnant)

  def timing do
    %{
      mating: Application.get_env(:gorgon, :mating_minutes, 204),
      gestation: Application.get_env(:gorgon, :gestation_minutes, 4320),
      recovery: Application.get_env(:gorgon, :recovery_minutes, 158),
      sire_success_recovery: Application.get_env(:gorgon, :sire_success_recovery_minutes, 282)
    }
  end

  @doc """
  `matings`: `[%{sire, dam, result, started_at}]` (names; started_at may be
  nil). Returns:

    * `open`: pending and pregnant matings, each with `stage`
      (`:mating`, `:awaiting_result`, `:pregnant`, `:due`), `until` (when the
      stage ends, nil without a start time)
    * `ready`: `%{name => time}` for horses still recovering or busy, from
      their latest timed attempt; only times after `now`
  """
  def status(matings, now, t \\ timing()) do
    open =
      for m <- matings, m.result in @open do
        {stage, until} = stage(m, now, t)
        Map.merge(m, %{stage: stage, until: until})
      end

    ready =
      matings
      |> Enum.filter(&(&1.started_at && &1.result != "checked"))
      |> Enum.flat_map(fn m ->
        [{m.sire, sire_ready(m, t)}, {m.dam, dam_ready(m, t)}]
      end)
      |> Enum.reject(fn {name, at} -> is_nil(name) or is_nil(at) end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {name, times} -> {name, Enum.max(times, NaiveDateTime)} end)
      |> Map.filter(fn {_, at} -> NaiveDateTime.after?(at, now) end)

    %{open: Enum.sort_by(open, &sort_key/1), ready: ready}
  end

  defp stage(%{started_at: nil, result: "pending"}, _now, _t), do: {:mating, nil}
  defp stage(%{started_at: nil, result: "pregnant"}, _now, _t), do: {:pregnant, nil}

  defp stage(%{result: "pending", started_at: s}, now, t) do
    ends = add(s, t.mating)
    if NaiveDateTime.after?(ends, now), do: {:mating, ends}, else: {:awaiting_result, ends}
  end

  defp stage(%{result: "pregnant", started_at: s}, now, t) do
    due = add(s, t.mating + t.gestation)
    if NaiveDateTime.after?(due, now), do: {:pregnant, due}, else: {:due, due}
  end

  # A pending result uses the base recovery (the earliest it could be).
  defp sire_ready(%{result: r} = m, t) when r in ["pregnant", "foal"],
    do: add(m.started_at, t.mating + Map.get(t, :sire_success_recovery, t.recovery))

  defp sire_ready(m, t), do: add(m.started_at, t.mating + t.recovery)

  # The mare: busy through the mating; then pregnant (ready after foaling and
  # recovery) or recovering from a failed attempt. A pending result counts
  # as busy until the mating ends.
  defp dam_ready(%{result: "pending"} = m, t), do: add(m.started_at, t.mating)
  defp dam_ready(%{result: "none"} = m, t), do: add(m.started_at, t.mating + t.recovery)

  defp dam_ready(%{result: r} = m, t) when r in ["pregnant", "foal"],
    do: add(m.started_at, t.mating + t.gestation + t.recovery)

  defp dam_ready(_, _), do: nil

  defp add(%NaiveDateTime{} = at, minutes), do: NaiveDateTime.add(at, minutes * 60, :second)

  # Soonest first; rows without a time last.
  defp sort_key(%{until: nil}), do: {1, 0}
  defp sort_key(%{until: u}), do: {0, NaiveDateTime.to_gregorian_seconds(u) |> elem(0)}

  @doc "A short countdown: `2d 21h`, `4h 30m`, `12m`, or `now`."
  def left(until, now) do
    secs = NaiveDateTime.diff(until, now)

    cond do
      secs <= 0 -> "now"
      secs >= 86_400 -> "#{div(secs, 86_400)}d #{div(rem(secs, 86_400), 3600)}h"
      secs >= 3600 -> "#{div(secs, 3600)}h #{div(rem(secs, 3600), 60)}m"
      true -> "#{max(div(secs, 60), 1)}m"
    end
  end
end

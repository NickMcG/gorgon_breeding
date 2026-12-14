defmodule Gorgon.Engine.TimersTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.Timers

  # The game's unmodified times (Nick, 2026-12-07).
  @t %{mating: 204, gestation: 4320, recovery: 158}

  defp m(sire, dam, result, started_at),
    do: %{sire: sire, dam: dam, result: result, started_at: started_at}

  test "a mating in progress, then waiting for its result" do
    row = m("197", "02B1", "pending", ~N[2026-12-08 10:00:00])

    %{open: [o], ready: ready} = Timers.status([row], ~N[2026-12-08 12:00:00], @t)
    assert o.stage == :mating and o.until == ~N[2026-12-08 13:24:00]
    # Stallion: mating + recovery; mare: until the mating ends.
    assert ready["197"] == ~N[2026-12-08 16:02:00]
    assert ready["02B1"] == ~N[2026-12-08 13:24:00]

    %{open: [o], ready: ready} = Timers.status([row], ~N[2026-12-08 14:00:00], @t)
    assert o.stage == :awaiting_result
    refute Map.has_key?(ready, "02B1")
  end

  test "pregnancy: due 3 days after the mating ends; the mare recovers after foaling" do
    row = m("197", "220", "pregnant", ~N[2026-12-07 09:00:00])
    %{open: [o], ready: ready} = Timers.status([row], ~N[2026-12-08 09:00:00], @t)
    assert o.stage == :pregnant and o.until == ~N[2026-12-10 12:24:00]
    assert ready["220"] == ~N[2026-12-10 15:02:00]
    refute Map.has_key?(ready, "197")

    %{open: [o]} = Timers.status([row], ~N[2026-12-10 13:00:00], @t)
    assert o.stage == :due
  end

  test "a stallion recovers longer after a successful mating (hypothesis, 2026-12-11)" do
    t = Map.put(@t, :sire_success_recovery, 282)
    # 227 x 221 started 06:01, pregnant: the game showed 227 ready at ~14:07.
    row = m("227", "221", "pregnant", ~N[2026-12-11 06:01:00])

    assert Timers.status([row], ~N[2026-12-11 12:03:00], t).ready["227"] ==
             ~N[2026-12-11 14:07:00]

    # A failed attempt keeps the base recovery (197 x 220, ready by 11:45).
    row = m("197", "220", "none", ~N[2026-12-11 05:43:00])

    assert Timers.status([row], ~N[2026-12-11 11:00:00], t).ready["197"] ==
             ~N[2026-12-11 11:45:00]
  end

  test "a failed attempt: both recover; the latest attempt counts" do
    rows = [
      m("197", "207", "none", ~N[2026-12-08 08:00:00]),
      m("197", "221", "pending", ~N[2026-12-08 14:00:00]),
      m("188", "207", "checked", ~N[2026-12-08 15:00:00])
    ]

    %{ready: ready} = Timers.status(rows, ~N[2026-12-08 14:30:00], @t)
    # 207 recovered at 14:02 (08:00 + 3 h 24 min + 2 h 38 min).
    refute Map.has_key?(ready, "207")

    assert Timers.status(rows, ~N[2026-12-08 14:00:00], @t).ready["207"] ==
             ~N[2026-12-08 14:02:00]

    assert ready["197"] == ~N[2026-12-08 20:02:00]
    # A check is not a mating.
    refute Map.has_key?(ready, "188")
  end

  test "rows without a start time are open but untimed" do
    rows = [m("226", "221", "pending", nil), m("197", "220", "pregnant", nil)]
    %{open: open, ready: ready} = Timers.status(rows, ~N[2026-12-08 12:00:00], @t)
    assert Enum.map(open, &{&1.stage, &1.until}) == [{:mating, nil}, {:pregnant, nil}]
    assert ready == %{}
  end

  test "countdown text" do
    now = ~N[2026-12-08 12:00:00]
    assert Timers.left(~N[2026-12-11 09:30:00], now) == "2d 21h"
    assert Timers.left(~N[2026-12-08 16:30:00], now) == "4h 30m"
    assert Timers.left(~N[2026-12-08 12:12:00], now) == "12m"
    assert Timers.left(~N[2026-12-08 11:00:00], now) == "now"
  end
end

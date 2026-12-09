defmodule Gorgon.Overlay.NextTimerTest do
  use ExUnit.Case, async: true

  alias Gorgon.Overlay

  @now ~N[2026-12-09 12:00:00]

  test "the soonest future timer, and matings needing a result" do
    status = %{
      now: @now,
      open: [
        %{dam: "Baby Horse 221", stage: :pregnant, until: ~N[2026-12-10 15:58:00]},
        %{dam: "Baby Horse 207", stage: :mating, until: ~N[2026-12-09 13:30:00]},
        %{dam: "Baby Horse 220", stage: :due, until: ~N[2026-12-09 11:00:00]},
        %{dam: "Baby Horse 201", stage: :pregnant, until: nil}
      ],
      ready: %{"Baby Horse 197" => ~N[2026-12-09 12:45:00]}
    }

    assert %{
             next: %{what: "ready", who: "Baby Horse 197", at: ~N[2026-12-09 12:45:00]},
             attention: 1
           } =
             Overlay.next_timer(status)

    assert %{next: %{what: "mating", who: "Baby Horse 207"}} =
             Overlay.next_timer(%{status | ready: %{}})

    assert %{next: nil, attention: 0} = Overlay.next_timer(%{now: @now, open: [], ready: %{}})
  end
end

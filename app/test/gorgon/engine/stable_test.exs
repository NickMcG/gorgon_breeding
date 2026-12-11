defmodule Gorgon.Engine.StableTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{Expect, Stable, Target}
  alias Gorgon.Fixtures

  @profile Gorgon.Species.Horse

  setup_all do
    params = Fixtures.model_params()
    g = Fixtures.genomes()
    target = Target.solve(@profile, params, "Standardbred")
    horse = fn name, sex -> %{name: name, sex: sex, states: g[name], score: nil} end

    %{
      target: target,
      ctx: Expect.context(@profile, params, target, nil, nil),
      horses: [
        horse.("Baby Horse 197", "male"),
        horse.("Baby Horse 188", "male"),
        horse.("Baby Horse 199", "female"),
        horse.("Baby Horse 207", "female"),
        horse.("Baby Horse 201", "female")
      ]
    }
  end

  defp row(r, name), do: Enum.find(r.rows, &(&1.name == name))

  defp set(states, i, ch),
    do:
      binary_part(states, 0, i) <> <<ch>> <> binary_part(states, i + 1, byte_size(states) - i - 1)

  test "loss: the round value without the horse", c do
    r = Stable.evaluate(c.ctx, c.target, c.horses, mares: 2)

    for h <- c.horses do
      without =
        Stable.evaluate(c.ctx, c.target, Enum.reject(c.horses, &(&1.name == h.name)), mares: 2)

      assert_in_delta row(r, h.name).loss, max(r.round_value - without.round_value, 0.0), 1.0e-6
    end

    # Two mares count: the third-best mare costs nothing, the best stallion does.
    mares = r.rows |> Enum.filter(&(&1.sex == "female")) |> Enum.sort_by(&(-elem(&1.best, 0)))
    assert List.last(mares).loss == 0.0
    assert Enum.max_by(r.rows, & &1.loss).loss > 0
    assert Enum.all?(r.rows, &(&1.verdict == :keep or &1.loss == 0.0))
  end

  test "unique alleles: the only carrier is flagged, a twin is not", c do
    h207 = Enum.find(c.horses, &(&1.name == "Baby Horse 207"))

    # A wanted allele none of these horses carries (the stable lacks several).
    i =
      Enum.find(Enum.sort(c.target.stat_positions), fn i ->
        not Enum.any?(c.horses, &Target.carries?(c.target.want[i], :binary.at(&1.states, i)))
      end)

    assert i
    want = c.target.want[i]

    carrier = %{
      h207
      | name: "Carrier",
        states: set(h207.states, i, if(want == :recessive, do: ?R, else: ?D))
    }

    r = Stable.evaluate(c.ctx, c.target, c.horses ++ [carrier], mares: 2)
    assert {i, want} in row(r, "Carrier").unique
    refute {i, want} in row(r, "Carrier").sex_unique
    assert row(r, "Carrier").verdict in [:keep, :check_alleles]

    r2 =
      Stable.evaluate(c.ctx, c.target, c.horses ++ [carrier, %{carrier | name: "Twin"}], mares: 2)

    refute {i, want} in row(r2, "Carrier").unique
    # Still the last female carrier? No: the twin is female too.
    refute {i, want} in row(r2, "Carrier").sex_unique
  end

  test "release: smallest loss first, never the last carrier unless allowed", c do
    r = Stable.evaluate(c.ctx, c.target, c.horses, mares: 1)
    rel = Stable.release(c.ctx, c.target, c.horses, 2, mares: 1)

    for p <- rel.picks, do: assert(p.unique == [] and p.headgear == [])
    assert length(rel.picks) + rel.short == 2
    # One mare counts: releasing two zero-loss horses keeps the round value.
    if Enum.count(r.rows, &(&1.loss == 0.0 and &1.unique == [])) >= 2 do
      assert_in_delta rel.round_value_after, r.round_value, 1.0e-6
    end

    # The sole carrier of a headgear candidate is protected.
    i =
      Enum.find(0..(@profile.layout().total - 1), fn i ->
        Enum.count(c.horses, &Target.carries?(:recessive, :binary.at(&1.states, i))) == 1
      end)

    [sole] = Enum.filter(c.horses, &Target.carries?(:recessive, :binary.at(&1.states, i)))
    rel = Stable.release(c.ctx, c.target, c.horses, 5, mares: 1, headgear: [{i, :recessive}])
    refute sole.name in Enum.map(rel.picks, & &1.name)

    rel =
      Stable.release(c.ctx, c.target, c.horses, 5,
        mares: 1,
        headgear: [{i, :recessive}],
        allow_allele_loss: true
      )

    assert length(rel.picks) == 5 and rel.short == 0
    assert rel.round_value_after == 0.0
  end

  test "release: protected horses are never chosen", c do
    all = Stable.release(c.ctx, c.target, c.horses, 5, mares: 1, allow_allele_loss: true)
    first = hd(all.picks).name

    rel =
      Stable.release(c.ctx, c.target, c.horses, 5,
        mares: 1,
        allow_allele_loss: true,
        protect: [first]
      )

    refute first in Enum.map(rel.picks, & &1.name)
    assert rel.short == 1
  end
end

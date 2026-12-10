defmodule Gorgon.Engine.HuntTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{Expect, Hunt, Target}
  alias Gorgon.Fixtures

  @profile Gorgon.Species.Horse

  setup_all do
    params = Fixtures.model_params()
    g = Fixtures.genomes()
    target = Target.solve(@profile, params, "Standardbred")
    horse = fn name, sex -> %{name: name, sex: sex, states: g[name], score: nil} end

    horses = [
      horse.("Baby Horse 197", "male"),
      horse.("Baby Horse 188", "male"),
      horse.("Baby Horse 199", "female"),
      horse.("Baby Horse 207", "female"),
      horse.("Baby Horse 201", "female")
    ]

    missing =
      Target.availability(@profile, params, target, for(h <- horses, do: {h.name, h.states})).missing

    {:ok, i08b2} = Gorgon.Genetics.Layout.index_of_coord(@profile.layout(), "08B2")

    %{
      g: g,
      target: target,
      ctx: Expect.context(@profile, params, target, nil, nil),
      horses: horses,
      missing: missing,
      headgear: [{i08b2, :recessive}],
      i08b2: i08b2
    }
  end

  defp set(states, i, ch),
    do:
      binary_part(states, 0, i) <> <<ch>> <> binary_part(states, i + 1, byte_size(states) - i - 1)

  defp opts(c, extra \\ []),
    do: Keyword.merge([mares: 2, headgear: c.headgear, missing: c.missing, free_slots: 3], extra)

  test "an allele no stable horse carries means capture", c do
    i = hd(c.missing)
    want = c.target.want[i]
    states = set(c.g["Baby Horse 207"], i, if(want == :recessive, do: ?R, else: ?D))

    r = Hunt.evaluate(c.ctx, c.target, c.horses, %{states: states, sex: "female"}, opts(c))

    assert {i, want} in r.missing
    assert r.verdict == :capture
    assert r.reason =~ "no stable horse carries"
  end

  test "the main headgear candidate (08B2 R or x) means capture", c do
    states = set(c.g["Baby Horse 207"], c.i08b2, ?x)
    r = Hunt.evaluate(c.ctx, c.target, c.horses, %{states: states, sex: "female"}, opts(c))

    assert [%{index: i, strong: true, state: :carries}] = r.headgear
    assert i == c.i08b2
    assert r.verdict == :capture
  end

  test "an all-unknown export carries nothing: skip, with the missing alleles listed as unknown",
       c do
    states = String.duplicate("?", byte_size(c.g["Baby Horse 207"]))
    r = Hunt.evaluate(c.ctx, c.target, c.horses, %{states: states, sex: "male"}, opts(c))

    assert r.verdict == :skip
    assert r.missing == [] and r.rare == []
    assert length(r.unknown_missing) == length(c.missing)
    assert [%{state: :unknown}] = r.headgear
  end

  test "sex unknown: judged both ways, the verdict uses the better", c do
    r =
      Hunt.evaluate(
        c.ctx,
        c.target,
        c.horses,
        %{states: c.g["Baby Horse 197"], sex: nil},
        opts(c)
      )

    assert Map.keys(r.by_sex) == ["female", "male"]
    assert r.gain == max(r.by_sex["male"].gain, r.by_sex["female"].gain)
    # A twin of 197 adds nothing as a stallion: 197 already covers every mare.
    assert r.by_sex["male"].gain == 0.0
  end

  test "gain equals the round value it adds", c do
    dam = c.g["Baby Horse 199"]
    r = Hunt.evaluate(c.ctx, c.target, c.horses, %{states: dam, sex: "female"}, opts(c))

    with_it =
      Gorgon.Engine.Stable.evaluate(
        c.ctx,
        c.target,
        c.horses ++ [%{name: "x", sex: "female", states: dam, score: nil}],
        mares: 2
      )

    without = Gorgon.Engine.Stable.evaluate(c.ctx, c.target, c.horses, mares: 2)
    assert_in_delta r.gain, with_it.round_value - without.round_value, 1.0e-6
  end

  test "with no free slot, names the horse it would replace (or itself)", c do
    r =
      Hunt.evaluate(
        c.ctx,
        c.target,
        c.horses,
        %{states: c.g["Baby Horse 199"], sex: "female"},
        opts(c, free_slots: 0)
      )

    assert r.replaces == :itself or match?({name, _} when is_binary(name), r.replaces)

    r3 =
      Hunt.evaluate(
        c.ctx,
        c.target,
        c.horses,
        %{states: c.g["Baby Horse 199"], sex: "female"},
        opts(c)
      )

    assert r3.replaces == nil
  end
end

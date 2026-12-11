defmodule Gorgon.Engine.FoldTest do
  use ExUnit.Case, async: true

  alias Gorgon.Engine.{Expect, Fold, Target}
  alias Gorgon.Fixtures

  @profile Gorgon.Species.Horse

  setup_all do
    params = Fixtures.model_params()
    g = Fixtures.genomes()
    target = Target.solve(@profile, params, "Standardbred")

    horse = fn name, sex, score, v ->
      %{name: name, sex: sex, states: g[name], score: score, breed: "Standardbred", virility: v}
    end

    horses = [
      horse.("Baby Horse 197", "male", 490.0, 85),
      horse.("Baby Horse 188", "male", 300.0, 85),
      horse.("Baby Horse 199", "female", 330.0, 60),
      horse.("Baby Horse 201", "female", nil, 60)
    ]

    # Missing also from 207, whose genome the test donors start from.
    missing =
      Target.availability(
        @profile,
        params,
        target,
        [{"207", g["Baby Horse 207"]} | for(h <- horses, do: {h.name, h.states})]
      ).missing

    env = %{
      profile: @profile,
      params: params,
      target: target,
      orders: nil,
      priors: List.to_tuple(List.duplicate(0.5, @profile.layout().total)),
      ctx: Expect.context(@profile, params, target, nil, nil)
    }

    %{g: g, target: target, horses: horses, missing: missing, env: env}
  end

  defp set(states, i, ch),
    do:
      binary_part(states, 0, i) <> <<ch>> <> binary_part(states, i + 1, byte_size(states) - i - 1)

  # A donor mare (207's genome) carrying one missing allele in `state`.
  defp donor(c, pick, state_for) do
    i = Enum.find(c.missing, &pick.(c.target.want[&1]))
    want = c.target.want[i]

    states = set(c.g["Baby Horse 207"], i, state_for.(want))
    {%{name: "Donor", sex: "female", states: states, virility: 60}, {i, want}}
  end

  defp homozygous(:recessive), do: ?R
  defp homozygous(:expressed), do: ?D

  test "unique alleles: wanted alleles the donor carries and no other horse does", c do
    {d, allele} = donor(c, fn _ -> true end, &homozygous/1)
    m207 = %{states: c.g["Baby Horse 207"]}
    assert Fold.unique_alleles(c.target, d.states, [m207 | c.horses]) == [allele]
    assert Fold.unique_alleles(c.target, c.g["Baby Horse 207"], [m207 | c.horses]) == []
  end

  test "today: only fillies are kept (back to 197); the mare anchor is not clarified", c do
    {d, allele} = donor(c, &(&1 == :expressed), &homozygous/1)
    {:ok, r} = Fold.run(c.env, d, c.horses, [allele], trials: 50)

    assert r.keep == ["female"]
    assert r.anchors["male"].name == "Baby Horse 197" and r.anchors["male"].clarified
    refute r.anchors["female"].clarified
    assert Enum.all?(r.gens, &(&1.p_female in [nil, 1.0]))
    assert r.bar == 0.95 * 490.0
    assert r.intercross == false
  end

  test "a clarified mare (copy of 197) lets colts carry the alleles too", c do
    {d, allele} = donor(c, &(&1 == :expressed), &homozygous/1)
    mare = Fold.clone(hd(c.horses), "female")
    assert mare.name == "(Baby Horse 197-level mare)"

    {:ok, r} = Fold.run(c.env, d, c.horses, [allele], trials: 50, extra: [mare])
    assert Enum.sort(r.keep) == ["female", "male"]
    assert r.first_partner == "Baby Horse 197"
  end

  test "generation 1: foals needed = 1 / (P(filly) x P(carrier))", c do
    # Donor mixed (x): half her foals carry it. 197 (V 85) x donor (F 60):
    # male 62.5%, so a kept foal is 0.375 x 0.5 of foals: 5.33 on average.
    {d, allele} = donor(c, &(&1 == :expressed), fn _ -> ?x end)
    {:ok, r} = Fold.run(c.env, d, c.horses, [allele], trials: 400, max_gens: 1)

    [g1] = r.gens
    assert r.first_partner == "Baby Horse 197"
    assert_in_delta g1.foals, 1 / (0.375 * 0.5), 0.6
  end

  test "a recessive allele gets the explicit carrier x carrier step", c do
    {d, allele} = donor(c, &(&1 == :recessive), &homozygous/1)
    {:ok, r} = Fold.run(c.env, d, c.horses, [allele], trials: 50, max_gens: 8)

    assert r.p_done > 0
    assert r.intercross
    assert r.intercross.p_ok > 0.9
    # Two carriers: a quarter of their foals are R/R.
    assert_in_delta r.intercross.foals, 4.0, 1.5
  end

  test "errors: no alleles, no clarified anchor", c do
    {d, allele} = donor(c, fn _ -> true end, &homozygous/1)
    assert Fold.run(c.env, d, c.horses, []) == {:error, :no_alleles}

    weak =
      Enum.map(c.horses, &%{&1 | score: &1.score && 100.0})
      |> List.replace_at(0, %{hd(c.horses) | score: 490.0, sex: "female"})

    # The best horse is now a mare: only colts are worth keeping, and the
    # donor (a mare) still has stallions to breed with.
    assert {:ok, r} = Fold.run(c.env, d, weak, [allele], trials: 5)
    assert r.keep == ["male"]
  end

  test "days per foal: 3 days of gestation plus 6 h 2 min per attempt", _c do
    assert_in_delta Fold.days(1, 1.0), (72 + 6 + 2 / 60) / 24, 1.0e-9
    assert_in_delta Fold.days(2, 0.5), 2 * (72 + 2 * (6 + 2 / 60)) / 24, 1.0e-9
  end
end

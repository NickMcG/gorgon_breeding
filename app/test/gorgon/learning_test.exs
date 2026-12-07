defmodule Gorgon.LearningTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer, Learning}

  setup do
    Importer.run(
      exports: Fixtures.exports_dir(),
      tracking: Fixtures.tracking_dir(),
      stats: Fixtures.stats_csv()
    )

    :ok
  end

  # Verified from Nick's 35 labelled horses (full genomes and tracking
  # snapshots). Correction 2026-12-04: Standardbred being checked first is
  # NOT forced by the data; only these orderings are.
  test "breed rule: what every feasible order agrees on" do
    r = Learning.refit_breeds()
    assert length(r.dataset) == 35
    s = r.summary

    assert s.breeds["Standardbred"].threshold == {12, 12}
    assert s.breeds["Statehelm"].threshold == {15, 18}
    assert {_, 17} = s.breeds["Plateau Pony"].threshold

    assert {"Standardbred", "Blanketed"} in s.forced_before
    assert {"Standardbred", "Plateau Pony"} in s.forced_before
    assert {"Statehelm", "Plateau Pony"} in s.forced_before
    refute {"Standardbred", "Statehelm"} in s.forced_before
  end

  test "a breeds fit is saved inactive and used by predictions once active" do
    {:ok, fit} = Learning.save_breeds_fit(Learning.refit_breeds())
    refute fit.active
    assert Engine.breed_orders() == nil
    # First fit of a new kind still waits visibly for approval.
    assert [notice] = Learning.pending_notices()
    assert notice =~ "breeds fit ##{fit.id}"

    {:ok, _} = Learning.activate(fit.id)
    assert length(Engine.breed_orders()) == 25

    {:ok, %{result: r}} = Engine.predict("Baby Horse 197", "Baby Horse 199", samples: 300)
    assert [%{"name" => "Standardbred", "basis" => "rule", "p_rule" => 1.0}] = r["breeds"]
  end

  test "a refit is saved inactive, announced, and only used once activated" do
    seed = Engine.active_model()
    assert Learning.pending_notices() == []

    r = Learning.refit_stats()
    assert length(r.dataset) == 17
    assert {:ok, fit} = Learning.save_stats_fit(r)

    refute fit.active
    assert fit.error == r.proposed.loo.error
    assert Engine.active_model().id == seed.id
    assert [notice] = Learning.pending_notices()
    assert notice =~ "--activate #{fit.id}"

    # Same data, same fit: not saved twice.
    assert {:exists, same} = Learning.save_stats_fit(Learning.refit_stats())
    assert same.id == fit.id

    assert {:ok, _} = Learning.activate(fit.id)
    assert Engine.active_model().id == fit.id
    assert Learning.pending_notices() == []

    # Activating it again keeps it active (2026-12-07: a second
    # `--activate 5` left no breeds fit active).
    assert {:ok, %{active: true}} = Learning.activate(fit.id)
    assert Engine.active_model().id == fit.id

    {:ok, %{result: result}} = Engine.predict("Baby Horse 197", "Baby Horse 199", samples: 200)
    assert result["model_version"] == fit.version
  end

  # CLAUDE.md: 08B2, 08C1 and 08E1 are D in every horse, so "recessive
  # there" is still a possible horn rule that no horse in the stable can test.
  test "horn finder: the always-dominant CR 8 positions stay untested" do
    r = Learning.find_trait("horn", pairs: false)
    # horn_combos.csv horses only: the frozen fixture has no `horns` column.
    assert r.trials == 37
    assert r.successes == 0

    for coord <- ~w(08B2 08C1 08E1) do
      {:ok, i} = Gorgon.Genetics.Layout.index_of_coord(Gorgon.Species.Horse.layout(), coord)
      assert %{carriers: []} = Enum.find(r.singles, &(&1.rule == {:single, i, :recessive}))
    end
  end

  test "activating an unknown fit fails" do
    assert {:error, :not_found} = Learning.activate(999_999)
  end
end

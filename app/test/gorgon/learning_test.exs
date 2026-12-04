defmodule Gorgon.LearningTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer, Learning}

  setup do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    :ok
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

    {:ok, %{result: result}} = Engine.predict("Baby Horse 197", "Baby Horse 199", samples: 200)
    assert result["model_version"] == fit.version
  end

  test "activating an unknown fit fails" do
    assert {:error, :not_found} = Learning.activate(999_999)
  end
end

defmodule Gorgon.Overlay.ModelsTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer, Learning}
  alias Gorgon.Overlay.Models

  setup do
    Importer.run(
      exports: Fixtures.exports_dir(),
      tracking: Fixtures.tracking_dir(),
      stats: Fixtures.stats_csv()
    )

    :ok
  end

  test "the review compares a refit on the current data with the active fit" do
    active = Engine.active_model()
    r = Models.review()

    assert r.stats.active.id == active.id
    assert r.stats.proposed.horses > 0
    assert is_float(r.stats.proposed.loo_error)
    assert length(r.stats.weights) == 7
    assert {"Standardbred", cells} = List.keyfind(r.stats.bases, "Standardbred", 0)
    assert length(cells) == 7
    assert r.stats.same_as_active == (active.params == r.stats.proposed.params)
    assert Models.refit_ready?(r) == not r.stats.same_as_active

    # No breeds fit active in the fixtures: the refit differs.
    assert r.breeds.orders > 0
    refute r.breeds.same_as_active
  end

  test "activating the refit saves it and makes it active; the review is then up to date" do
    before = Engine.active_model()
    assert {:ok, fit} = Models.activate_refit("stats")
    assert fit.active
    assert Engine.active_model().id == fit.id
    refute fit.id == before.id

    r = Models.review()
    assert r.stats.same_as_active
    refute Models.refit_ready?(r)

    # Activating again finds the saved fit instead of saving a copy.
    n = length(Learning.list_fits())
    assert {:ok, again} = Models.activate_refit("stats")
    assert again.id == fit.id
    assert length(Learning.list_fits()) == n

    assert {:ok, b} = Models.activate_refit("breeds")
    assert Engine.active_model(Gorgon.Species.Horse, "breeds").id == b.id
    assert Models.review().breeds.same_as_active
  end

  test "a saved fit can be activated by id" do
    {:ok, fit} = Learning.save_stats_fit(Learning.refit_stats())
    assert [%{id: id}] = Enum.filter(Models.review().pending, &(&1.kind == "stats"))
    assert id == fit.id
    assert {:ok, _} = Models.activate(fit.id)
    assert Engine.active_model().id == fit.id
  end
end

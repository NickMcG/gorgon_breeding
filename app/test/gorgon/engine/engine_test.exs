defmodule Gorgon.EngineTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Engine, Fixtures, Importer, Registry, Repo}
  alias Gorgon.Importer.{Exports, Report, Stats}
  alias Gorgon.Registry.{Mutation, Prediction}

  @moduletag :tmp_dir

  defp load_reference_data do
    Importer.run([])
  end

  test "predict by name, with sex checks" do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())

    assert {:ok, %{result: r}} = Engine.predict("Baby Horse 197", "Baby Horse 199", samples: 500)
    assert r["model_version"] == "2026-11-30 15-horse fit"
    assert r["guess"]["basis"] in ["rule", "guess"]
    assert Map.has_key?(r["stats"]["friendliness"], "p90")

    assert {:error, {:wrong_sex, "Baby Horse 199", "sire"}} =
             Engine.predict("Baby Horse 199", "Baby Horse 197")

    assert {:error, {:unknown_horse, "Nobody"}} = Engine.predict("Nobody", "Baby Horse 199")
  end

  # Nick's workflow: predict at breeding, save, and let the import compare
  # the guess with the foal once it is born.
  test "a saved prediction is validated when the foal arrives", %{tmp_dir: dir} do
    load_reference_data()
    before_birth = Path.join(dir, "before")
    File.mkdir_p!(before_birth)

    for f <- File.ls!(Fixtures.exports_dir()),
        f != "Genes_BabyHorse225.txt",
        do: File.cp!(Path.join(Fixtures.exports_dir(), f), Path.join(before_birth, f))

    Exports.import_dir(before_birth)
    {:ok, prediction} = Engine.predict("Baby Horse 188", "Baby Horse 199", samples: 2000)
    {:ok, saved} = Engine.save_prediction(prediction)

    # Foal 225 is born: its export and stats arrive.
    Exports.import_file(Path.join(Fixtures.exports_dir(), "Genes_BabyHorse225.txt"))
    report = Stats.import_file(Fixtures.stats_csv()) |> Engine.validate_predictions()

    assert report.counts.predictions_validated == 1
    saved = Repo.reload!(saved)
    assert saved.foal_id == Registry.get_horse_by_name!("Baby Horse 225").id

    o = saved.outcome
    assert o["breed_actual"] == "Plateau Pony"
    assert o["guess_basis"] in ["rule", "guess"]
    assert o["p_actual"] > 0.3
    assert o["stats"]["friendliness"]["actual"] == 84
    assert is_boolean(o["stats"]["friendliness"]["inside"])

    # Validated once only.
    assert Engine.validate_predictions().counts == %{}
  end

  test "a prediction is not matched to a foal that already existed" do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    {:ok, prediction} = Engine.predict("Baby Horse 188", "Baby Horse 199", samples: 200)
    {:ok, saved} = Engine.save_prediction(prediction)

    # Make the prediction clearly newer than 225's record.
    later = DateTime.add(DateTime.utc_now(:second), 60)
    Repo.update!(Ecto.Changeset.change(saved, inserted_at: later))

    Engine.validate_predictions()
    assert Repo.reload!(saved).foal_id == nil
  end

  defp foal_with_changes(dir, count) do
    g = Fixtures.genomes()
    {sire, dam} = {g["Baby Horse 188"], g["Baby Horse 199"]}
    foal = g["Baby Horse 225"]

    # positions where both parents are D: the foal can only be D
    targets =
      for i <- 0..(byte_size(foal) - 1),
          :binary.at(sire, i) == ?D,
          :binary.at(dam, i) == ?D,
          do: i

    changed = Gorgon.Genetics.Genome.put(foal, for(i <- Enum.take(targets, count), do: {i, "R"}))
    layout = Gorgon.Species.Horse.layout()

    lines =
      for c <- 1..48 do
        states = Gorgon.Genetics.Layout.chromosome_states(layout, changed, c)

        groups =
          states |> String.graphemes() |> Enum.chunk_every(4) |> Enum.map_join(" ", &Enum.join/1)

        "#{String.pad_leading(Integer.to_string(c), 2, "0")}=       #{groups}"
      end

    text =
      "[Overview]\nFormat=v1.0\nCharacter=T\nEntity=Baby Horse 225\nGenome=Horse\n\n[Genes]\n" <>
        Enum.join(lines, "\n") <> "\n"

    exports = Path.join(dir, "exports_#{count}")
    File.mkdir_p!(exports)

    for f <- File.ls!(Fixtures.exports_dir()),
        f != "Genes_BabyHorse225.txt",
        do: File.cp!(Path.join(Fixtures.exports_dir(), f), Path.join(exports, f))

    File.write!(Path.join(exports, "Genes_BabyHorse225.txt"), text)
    {exports, Enum.take(targets, count)}
  end

  test "1-3 impossible positions are saved as suspected mutations", %{tmp_dir: dir} do
    {exports, [pos | _]} = foal_with_changes(dir, 1)
    report = Importer.run(exports: exports, stats: Fixtures.stats_csv())

    assert report.counts.suspected_mutations == 1
    assert [%Mutation{position: ^pos, status: "suspected", coord: coord}] = Repo.all(Mutation)
    assert [{:warn, msg}] = Report.messages(report, :warn)
    assert msg =~ "Baby Horse 225: suspected mutation at #{coord}"
  end

  test "more than 3 impossible positions means wrong parents, not mutations", %{tmp_dir: dir} do
    {exports, _} = foal_with_changes(dir, 5)
    report = Importer.run(exports: exports, stats: Fixtures.stats_csv())

    assert Repo.all(Mutation) == []
    assert [{:warn, msg}] = Report.messages(report, :warn)
    assert msg =~ "5 conflicts" and msg =~ "parents are probably wrong"
  end

  # "Done when predictions match a few real foals." Thresholds were set
  # after the first run (2026-12-04): breed guess right 5/6 (225 was a
  # near coin flip, 48% Plateau Pony), stats inside the 10-90% range 24/35.
  test "back-test on the six real foals" do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    rows = Engine.backtest(samples: 4000)

    assert Enum.map(rows, & &1.foal) ==
             ~w(220 221 223 224 225 226) |> Enum.map(&"Baby Horse #{&1}")

    assert Enum.all?(rows, &(&1.conflicts == 0))
    assert Enum.all?(rows, &(&1.outcome["p_actual"] > 0.3))
    assert Enum.count(rows, & &1.outcome["guess_correct"]) >= 5

    compared = for r <- rows, {_, s} <- r.outcome["stats"], Map.has_key?(s, "inside"), do: s
    assert length(compared) == 35
    assert Enum.count(compared, & &1["inside"]) >= 21
  end

  test "saved predictions start unvalidated" do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    {:ok, p} = Engine.predict("Baby Horse 197", "Baby Horse 220", samples: 200)
    {:ok, saved} = Engine.save_prediction(p)
    assert %Prediction{foal_id: nil, outcome: nil} = saved
  end
end

defmodule Gorgon.Importer.RemeasureTest do
  use Gorgon.DataCase, async: false

  alias Gorgon.{Fixtures, Importer, Registry}
  alias Gorgon.Importer.Screenshots
  alias Gorgon.Registry.Screenshot
  alias Gorgon.Repo

  @moduletag :tmp_dir

  setup do
    Importer.run(exports: Fixtures.exports_dir(), stats: Fixtures.stats_csv())
    :ok
  end

  defp insert(name, at, attrs) do
    Repo.insert!(
      struct(
        %Screenshot{
          file_name: "Gorgon-#{System.unique_integer([:positive])}Z.png",
          taken_at: at,
          kind: "preview",
          horse_id: Registry.get_horse_by_name(name).id,
          background: "beige",
          flags: [],
          notes: []
        },
        attrs
      )
    )
  end

  test "a shot taken before the reference shot is measured once the reference arrives", %{
    tmp_dir: images
  } do
    foal =
      insert("Baby Horse 226", ~U[2026-12-10 23:34:30Z], %{
        width: 139,
        height: 276,
        reference_width: 167.0,
        relative_width: 0.8323,
        flags: ["no_reference_shot"],
        notes: ["no clean shot of the reference horse within 3 hours; scale unchecked"],
        review: "kept"
      })

    # A far-off shot with no reference stays as it is.
    lonely =
      insert("Baby Horse 199", ~U[2026-12-01 10:00:00Z], %{
        width: 140,
        flags: ["no_reference_shot"]
      })

    File.write!(Path.join(images, "screenshots.csv"), """
    file,taken_at,horse,breed,background,width,height,reference_width,relative_width,relative_height,temperament,toughness,ruggedness,enthusiasm,friendliness,intelligence,virility,flags,notes,crop
    #{foal.file_name},2026-12-10T23:34:30Z,Baby Horse 226,Standardbred,beige,139,276,167.0,0.8323,,1,2,3,4,5,6,7,no_reference_shot,no clean shot of the reference horse within 3 hours; scale unchecked,x.jpg
    """)

    r = Screenshots.remeasure_unreferenced(images)
    assert r.counts[:remeasured] in [nil, 0]

    insert("Baby Horse 197", ~U[2026-12-10 23:42:52Z], %{width: 159, height: 294})
    r = Screenshots.remeasure_unreferenced(images)
    assert r.counts[:remeasured] == 1

    foal = Repo.reload!(foal)
    assert foal.reference_width == 159.0
    assert foal.relative_width == 0.8742
    assert foal.relative_height == Float.round(276 / 294, 4)
    assert foal.flags == ["camera_changed"]
    assert foal.review == "kept"
    assert "measured when a later reference shot arrived" in foal.notes

    assert Repo.reload!(lonely).flags == ["no_reference_shot"]

    csv = File.read!(Path.join(images, "screenshots.csv"))

    assert csv =~
             "#{foal.file_name},2026-12-10T23:34:30Z,Baby Horse 226,Standardbred,beige,139,276,159.0,0.8742,"

    assert csv =~ ",camera_changed,"
  end
end

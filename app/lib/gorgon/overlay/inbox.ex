defmodule Gorgon.Overlay.Inbox do
  @moduledoc """
  What arrived and needs Nick's attention:

    * screenshots the watcher imported in review mode (`review: "pending"`),
      each with a form drafted from what was read on screen and what is
      already in horse_stats.csv;
    * active horses with genes but no stats yet (no horse_stats.csv row).

  `keep/2` writes the form to horse_stats.csv (a new row for a new horse,
  otherwise the changed fields), marks the open mating of its parents `foal`
  when the row is new, re-imports, and then moves the original to the macOS
  Trash only if the shot has no flags (the rule for every screenshot).
  `dismiss/1` writes and moves nothing.
  """

  import Ecto.Query

  alias Gorgon.Engine
  alias Gorgon.Engine.StatModel
  alias Gorgon.Importer.{MatingLog, Matings, Report, Screenshots, Stats, StatsLog}
  alias Gorgon.Native.PreviewScan
  alias Gorgon.Overlay
  alias Gorgon.Registry
  alias Gorgon.Registry.{Horse, Mating, Observation, Screenshot}
  alias Gorgon.Repo

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)
  @looks ~w(height_vs_197 coat markings mane effects horns)
  @fields ~w(sex breed sire dam) ++ @stats ++ @looks ++ ~w(notes)

  def stats, do: @stats
  def looks, do: @looks
  def fields, do: @fields

  @doc "Screenshots waiting for review, oldest first."
  def pending do
    Repo.all(
      from s in Screenshot,
        where: s.review == "pending",
        order_by: [asc: s.taken_at, asc: s.id],
        preload: :horse
    )
  end

  @doc """
  Active horses with no genome: the stable's rankings (Stable, release
  suggestions, plan) cannot include them until their genes are exported.
  """
  def missing_genes do
    Repo.all(
      from h in Horse,
        where: h.status == "active",
        where: fragment("NOT EXISTS (SELECT 1 FROM genomes g WHERE g.horse_id = ?)", h.id),
        order_by: h.name,
        select: h.name
    )
  end

  @doc "Active horses with a genome but no recorded stats (no row, or a row with every stat blank)."
  def missing_stats do
    Repo.all(
      from h in Horse,
        left_join: o in Observation,
        on: o.horse_id == h.id,
        where: h.status == "active",
        where:
          is_nil(o.id) or
            (is_nil(o.temperament) and is_nil(o.toughness) and is_nil(o.ruggedness) and
               is_nil(o.enthusiasm) and is_nil(o.friendliness) and is_nil(o.intelligence) and
               is_nil(o.virility)),
        where: fragment("EXISTS (SELECT 1 FROM genomes g WHERE g.horse_id = ?)", h.id),
        order_by: h.name,
        select: h.name
    )
  end

  def count, do: length(pending()) + length(missing_stats())

  def get(id) do
    case Repo.get(Screenshot, id) do
      nil -> nil
      s -> Repo.preload(s, :horse)
    end
  end

  @doc "The horse's name for a shot: the registry match, else the name read."
  def name(%Screenshot{horse: %Horse{name: n}}), do: n
  def name(%Screenshot{text: text}), do: text && text["name"]

  @doc """
  Form values (`%{field => string}`) for a shot. A non-blank value already in
  horse_stats.csv wins (stats are fixed at birth, so a different reading is a
  misread or a recording error; both show on the card); otherwise the value
  read on screen.
  """
  def draft(%Screenshot{} = s) do
    text = s.text || %{}
    row = StatsLog.get(Overlay.stats_path(), name(s)) || %{}
    read = read_values(s)

    Map.new(@fields, fn f ->
      {f, if(blank?(row[f]), do: read[f] || "", else: row[f])}
    end)
    |> Map.put("name", name(s) || "")
    |> Map.put("new?", row == %{})
    |> then(fn d -> if d["new?"], do: Map.put(d, "notes", new_notes(s, text)), else: d end)
  end

  @doc "What the shot itself says, as form strings (blank when not read)."
  def read_values(%Screenshot{} = s) do
    text = s.text || %{}
    st = text["stats"] || %{}

    Map.new(@stats, &{&1, st[&1] && to_string(st[&1])})
    |> Map.merge(%{
      "sex" => text["sex"],
      "breed" => text["breed"],
      "sire" => parent(text["father"]),
      "dam" => parent(text["mother"]),
      "height_vs_197" => height(s)
    })
  end

  defp parent(nil), do: nil

  defp parent(shown) do
    case Screenshots.find_horse(shown) do
      %Horse{name: n} -> n
      nil -> shown
    end
  end

  @doc """
  Height compared with the reference horse, in the wording horse_stats.csv
  uses, from a standard preview whose outline and scale are clean; nil
  otherwise.
  """
  def height(%Screenshot{kind: "preview", relative_width: r} = s) when is_number(r) do
    # camera_changed is fine: the size is relative to this session's own
    # reference shot, which is what a re-shot after a camera move is for.
    bad = ~w(no_panel panel_shape no_horse_outline faint_outline broken_outline touches_edge
             not_head_on no_reference_shot)

    if Enum.any?(s.flags, &(&1 in bad)) do
      nil
    else
      word =
        cond do
          r < 0.99 -> "shorter"
          r > 1.01 -> "taller"
          true -> "same height"
        end

      date = s.taken_at |> local() |> NaiveDateTime.to_date()

      camera =
        if "camera_changed" in s.flags,
          do:
            ", against this session's #{ref_short()} shot: camera changed, " <>
              "#{ref_short()} = #{round(s.reference_width)} px",
          else: ""

      "#{word} (#{:erlang.float_to_binary(r * 1.0, decimals: 2)} x #{ref_short()}, " <>
        "head-on width, #{s.background}, #{date}#{camera})"
    end
  end

  def height(_), do: nil

  defp ref_short do
    {name, _} = Application.get_env(:gorgon, :preview_reference, {"Baby Horse 197", 167})
    name |> String.split(" ") |> List.last()
  end

  defp new_notes(s, text) do
    capped =
      for c <- text["capped"] || [], do: "#{c} shown as 100+ (capped)"

    Enum.join(
      ["stats read from screenshot #{Calendar.strftime(local(s.taken_at), "%Y-%m-%d %H:%M")}"] ++
        capped,
      "; "
    )
  end

  @doc "The model's stats from the horse's genome for `breed`, or nil."
  def prediction(name, breed) when is_binary(name) and is_binary(breed) and breed != "" do
    with %Horse{} = h <- Registry.get_horse_by_name(name),
         states when states != nil <- Registry.current_states(h.id),
         {:ok, t} <- Engine.target() do
      p = StatModel.predict(Gorgon.Species.Horse, Engine.params(t.model), states, breed)
      Map.new(p, fn {k, v} -> {to_string(k), v} end)
    else
      _ -> nil
    end
  rescue
    # An unknown breed name read from the screen.
    _ -> nil
  end

  def prediction(_, _), do: nil

  # ---- actions ---------------------------------------------------------------

  @doc """
  Keeps a reviewed shot: writes horse_stats.csv from `params` and re-imports.
  Returns `{:ok, summary}` or `{:error, message}` (nothing written).
  """
  def keep(id, params) do
    with %Screenshot{review: "pending"} = s <- get(id) || {:error, "screenshot not found"},
         {:ok, name, values} <- validate(params) do
      existing = StatsLog.get(Overlay.stats_path(), name)
      # Only columns the file has (an older file may lack some).
      values = Map.take(values, StatsLog.columns(Overlay.stats_path()))

      written =
        if existing do
          changes = for {k, v} <- values, (existing[k] || "") != v, into: %{}, do: {k, v}

          if changes == %{},
            do: {:ok, :unchanged},
            else: StatsLog.update(Overlay.stats_path(), name, changes)
        else
          StatsLog.add(
            Overlay.stats_path(),
            Map.merge(values, %{"name" => name, "status" => "active"})
          )
        end

      with {:ok, _} <- written do
        report = Stats.import_file(Overlay.stats_path(), Report.new())
        foal = if existing, do: nil, else: mark_foal(name, values["sire"], values["dam"])
        horse = Registry.get_horse_by_name(name)
        trashed = trash(s)

        s
        |> Ecto.Changeset.change(review: "kept", horse_id: (horse && horse.id) || s.horse_id)
        |> Repo.update!()

        Overlay.broadcast(:inbox)

        {:ok,
         %{
           name: name,
           new?: existing == nil,
           unchanged?: written == {:ok, :unchanged},
           foal_of: foal,
           trashed?: trashed,
           warnings: Report.messages(report, :error) ++ Report.messages(report, :warn)
         }}
      else
        {:error, e} -> {:error, "horse_stats.csv not written: #{inspect(e)}"}
      end
    else
      %Screenshot{} -> {:error, "already reviewed"}
      {:error, msg} -> {:error, msg}
    end
  end

  @doc "Dismisses a shot: nothing is written or moved."
  def dismiss(id) do
    case get(id) do
      %Screenshot{review: "pending"} = s ->
        s |> Ecto.Changeset.change(review: "dismissed") |> Repo.update!()
        Overlay.broadcast(:inbox)
        :ok

      _ ->
        {:error, "not pending"}
    end
  end

  defp validate(params) do
    name = String.trim(params["name"] || "")
    values = Map.new(@fields, &{&1, String.trim(params[&1] || "")})

    bad_stats =
      for s <- @stats,
          v = values[s],
          v != "",
          not match?({n, ""} when n in 0..100, Integer.parse(v)),
          do: s

    bad_parents =
      for p <- ~w(sire dam), v = values[p], v != "", Registry.get_horse_by_name(v) == nil, do: v

    cond do
      name == "" -> {:error, "no name"}
      values["sex"] not in ~w(male female) -> {:error, "sex must be male or female"}
      bad_stats != [] -> {:error, "not a stat value (0-100): #{Enum.join(bad_stats, ", ")}"}
      bad_parents != [] -> {:error, "unknown parent: #{Enum.join(bad_parents, ", ")}"}
      true -> {:ok, name, values}
    end
  end

  # A new horse whose parents have an open (pending or pregnant) mating: that
  # mating produced it.
  defp mark_foal(_name, sire, dam) when sire == "" or dam == "", do: nil

  defp mark_foal(name, sire, dam) do
    open? =
      Repo.exists?(
        from m in Mating,
          join: s in assoc(m, :sire),
          join: d in assoc(m, :dam),
          where: s.name == ^sire and d.name == ^dam and m.result in ["pending", "pregnant"]
      )

    if open? do
      MatingLog.record(Overlay.matings_path(), %{sire: sire, dam: dam, result: "foal", foal: name})

      Matings.import_file(Overlay.matings_path(), Report.new())
      {sire, dam}
    end
  end

  # Unflagged standard previews and views only, as for every screenshot.
  defp trash(%Screenshot{flags: [], kind: kind, file_name: file})
       when kind in ["preview", "view"] do
    dir = Application.get_env(:gorgon, :screenshots_dir)
    path = dir && Path.join(dir, file)

    with true <- Application.get_env(:gorgon, :trash_screenshots, false),
         true <- is_binary(path) and File.exists?(path),
         :ok <- PreviewScan.trash(path) do
      Repo.update_all(from(x in Screenshot, where: x.file_name == ^file), set: [trashed: true])
      true
    else
      _ -> false
    end
  end

  defp trash(_), do: false

  defp blank?(v), do: v in [nil, ""]

  defp local(utc), do: Overlay.local(utc)
end

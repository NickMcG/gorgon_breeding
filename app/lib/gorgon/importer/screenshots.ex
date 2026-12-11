defmodule Gorgon.Importer.Screenshots do
  @moduledoc """
  Imports game screenshots (`Gorgon-YYYY-MM-DD-HH-MM-SSZ.png`).

  Each new file is scanned (`Gorgon.Native.PreviewScan`). A stable preview
  (the panel was found and the name and breed were read) is matched to a
  horse; its silhouette is measured against the reference horse's shots in
  the same session (within #{3} hours), its stats and breed are checked
  against the registry (missing stats are filled in), and a half-size crop
  and silhouette mask are saved under `horse_images_dir/<date>/`. Every
  preview is also appended to `screenshots.csv` there, which is the durable
  record once the original is gone.

  `views: [file]` marks shots that are extra views (camera rotated or
  zoomed, for coat, markings and headgear), not the standard head-on view:
  they get a full-size crop and the name/stat checks, but no size is
  measured or recorded.

  Low-confidence reasons become `flags`. An imported preview with no flags is
  moved to the macOS Trash (recoverable) unless `keep: true` or the
  `:trash_screenshots` config is false. Flagged previews and other
  screenshots are never moved. Every file is recorded so it is scanned once;
  `recheck_flagged: true` scans flagged previews again.

  `review: true` (the overlay watcher) records previews and views as
  `review: "pending"` for the inbox and stops there: nothing is moved to the
  Trash and no stats are filled in until Nick keeps the shot
  (`Gorgon.Overlay.Inbox.keep/2`).
  """

  require Logger

  import Ecto.Query

  alias Gorgon.Importer.{PreviewText, Report}
  alias Gorgon.Native.PreviewScan
  alias Gorgon.Registry
  alias Gorgon.Registry.Screenshot
  alias Gorgon.Repo

  @file_re ~r/^Gorgon-(\d{4})-(\d\d)-(\d\d)-(\d\d)-(\d\d)-(\d\d)Z\.png$/
  @session_seconds 3 * 3600
  @no_reference_note "no clean shot of the reference horse within 3 hours; scale unchecked"
  # Width change (px) of the reference horse that means the camera moved.
  @camera_tolerance 2
  # A silhouette whose pixels are mostly close to the background colour is
  # hard to separate from it (e.g. a pale horse on beige).
  @max_weak_edge 0.15
  # Foreground pieces outside the main shape, as a share of its area.
  @max_stray 0.02
  # Head-on silhouettes are about half as wide as tall (0.48-0.56 in every
  # standard shot of 2026-12-04); a rotated camera gives a much wider shape.
  @max_head_on_aspect 0.8

  @csv_columns ~w(file taken_at horse breed background width height reference_width relative_width relative_height) ++
                 PreviewText.stats() ++ ~w(flags notes crop)

  @doc """
  Options: `:dir` (default config `:screenshots_dir`), `:images_dir`
  (config `:horse_images_dir`), `:keep`, `:dry_run`, `:recheck_flagged`,
  `:views` (file names of extra views), `:review`.
  """
  def import_dir(opts \\ [], report \\ Report.new()) do
    dir = opts[:dir] || Application.fetch_env!(:gorgon, :screenshots_dir)
    images = opts[:images_dir] || Application.fetch_env!(:gorgon, :horse_images_dir)

    review? = Keyword.get(opts, :review, false)

    trash? =
      Application.get_env(:gorgon, :trash_screenshots, false) and
        not Keyword.get(opts, :keep, false) and not review?

    dry? = Keyword.get(opts, :dry_run, false)

    case File.ls(dir) do
      {:error, reason} ->
        Report.error(report, "#{dir}: #{:file.format_error(reason)}")

      {:ok, names} ->
        known = Map.new(Repo.all(Screenshot), &{&1.file_name, &1})

        shots =
          for name <- Enum.sort(names), taken = taken_at(name), taken != nil, do: {name, taken}

        todo = Enum.filter(shots, fn {name, _} -> rescan?(known[name], opts) end)
        report = Report.count(report, :screenshots_seen_before, length(shots) - length(todo))
        views = MapSet.new(opts[:views] || [])
        todo_names = MapSet.new(todo, &elem(&1, 0))

        report =
          Enum.reduce(MapSet.difference(views, todo_names), report, fn v, r ->
            Report.error(r, "#{v}: not a new screenshot in #{dir}")
          end)

        tmp = Path.join(System.tmp_dir!(), "gorgon_scan_#{System.unique_integer([:positive])}")
        File.mkdir_p!(tmp)

        try do
          {scans, report} =
            Enum.map_reduce(todo, report, fn {name, taken}, report ->
              scan(Path.join(dir, name), name, taken, tmp, MapSet.member?(views, name), report)
            end)

          scans = Enum.reject(scans, &is_nil/1)
          refs = reference_shots(scans)

          scans
          |> Enum.reduce(report, fn s, report ->
            s
            |> judge(refs)
            |> Map.put(:review, if(review? and s.kind in ["preview", "view"], do: "pending"))
            |> commit(known[s.file_name], images, dir, trash?, dry?, report)
          end)
          |> then(&if(dry?, do: &1, else: remeasure_unreferenced(images, &1)))
        after
          File.rm_rf(tmp)
        end
    end
  end

  defp rescan?(nil, _opts), do: true

  defp rescan?(%Screenshot{kind: kind, flags: [_ | _]}, opts) when kind in ["preview", "view"],
    do: !!opts[:recheck_flagged]

  defp rescan?(_, _), do: false

  @doc "UTC time from a game screenshot file name, or nil for other files."
  def taken_at(name) do
    case Regex.run(@file_re, name) do
      [_ | parts] ->
        [y, mo, d, h, mi, s] = Enum.map(parts, &String.to_integer/1)

        case NaiveDateTime.new(y, mo, d, h, mi, s) do
          {:ok, ndt} -> DateTime.from_naive!(ndt, "Etc/UTC")
          _ -> nil
        end

      _ ->
        nil
    end
  end

  # ---- scanning ------------------------------------------------------------

  defp scan(path, name, taken, tmp, view?, report) do
    base = Path.rootname(name)
    crop = Path.join(tmp, base <> ".jpg")
    mask = Path.join(tmp, base <> ".png")

    case PreviewScan.analyze(path, crop, mask, full: view?) do
      {:ok, json} ->
        text = read_text(path, json)
        s = build(name, taken, json, text, crop, mask)

        cond do
          not view? ->
            {s, report}

          s.kind == "preview" ->
            {as_view(s), report}

          true ->
            {s, Report.warn(report, "#{name}: given as an extra view, but not a stable preview")}
        end

      {:error, e} ->
        {nil, Report.error(report, "#{name}: scan failed: #{inspect(e)}")}
    end
  end

  defp read_text(path, json) do
    parsed = PreviewText.parse(json["infoText"] || [])

    with {stats, boxes} when boxes != [] <- Enum.unzip(parsed.retry),
         {:ok, texts} <- PreviewScan.ocr(path, boxes) do
      PreviewText.fill(parsed, Enum.zip(stats, texts))
    else
      _ -> parsed
    end
  end

  @doc false
  # A scan as plain data (also built directly by tests from JSON fixtures).
  def build(name, taken, json, text, crop \\ nil, mask \\ nil) do
    sil = json["silhouette"]
    panel = json["panel"]
    preview? = text.name != nil and text.breed != nil
    labels = Enum.map(json["panelText"] ++ json["infoText"], & &1["text"])

    %{
      file_name: name,
      taken_at: taken,
      kind: if(preview?, do: "preview", else: "other"),
      panel: panel,
      background: background_name(json["background"]),
      silhouette: sil,
      width: sil && sil["width"],
      height: sil && sil["height"],
      text: text,
      menu_open: Enum.any?(labels, &String.starts_with?(&1, "Use Bright")),
      crop: crop,
      mask: mask,
      horse: if(preview?, do: find_horse(text.name))
    }
  end

  @doc false
  # An extra view: no size is measured or recorded.
  def as_view(s), do: %{s | kind: "view", width: nil, height: nil, mask: nil}

  defp background_name([0, 0, 0]), do: "black"
  defp background_name([178, 156, 134]), do: "beige"
  defp background_name(nil), do: nil
  defp background_name(rgb), do: Enum.join(rgb, ",")

  @doc """
  Finds a horse by the name read from the screen. OCR confuses `l` and `I`
  ("Wild Horse Cl Female" reads as "CI"), so a unique match ignoring that
  (and case) is accepted.
  """
  def find_horse(nil), do: nil

  def find_horse(name) do
    Registry.get_horse_by_name(name) ||
      case Enum.filter(Registry.list_horses(), &(fold(&1.name) == fold(name))) do
        [horse] -> horse
        _ -> nil
      end
  end

  defp fold(name), do: name |> String.downcase() |> String.replace("l", "i") |> String.trim()

  # ---- judging -------------------------------------------------------------

  # Reference shots: previews of the reference horse with a clean outline,
  # from this batch and from earlier imports.
  defp reference_shots(scans) do
    {ref_name, _} = reference()

    earlier =
      from(s in Screenshot,
        join: h in assoc(s, :horse),
        where: h.name == ^ref_name and s.kind == "preview" and not is_nil(s.width),
        select: %{taken_at: s.taken_at, width: s.width, height: s.height, flags: s.flags}
      )
      |> Repo.all()
      |> Enum.reject(fn r -> Enum.any?(r.flags, &(&1 in outline_flags())) end)

    batch =
      for s <- scans,
          s.horse && s.horse.name == ref_name,
          s.width,
          outline_problems(s) == [],
          do: %{taken_at: s.taken_at, width: s.width, height: s.height}

    batch ++ earlier
  end

  defp reference, do: Application.get_env(:gorgon, :preview_reference, {"Baby Horse 197", 167})

  defp outline_flags,
    do:
      ~w(no_panel panel_shape no_horse_outline faint_outline broken_outline touches_edge not_head_on)

  # The preview panel is 751x462 at every stable window size seen so far; a
  # different shape means part of it was mistaken for something else.
  @panel_aspect 751 / 462
  @aspect_tolerance 0.03

  defp outline_problems(s) do
    sil = s.silhouette
    panel = s.panel

    cond do
      panel == nil ->
        ["no_panel"]

      abs(panel["w"] / panel["h"] / @panel_aspect - 1) > @aspect_tolerance ->
        ["panel_shape"]

      sil == nil ->
        ["no_horse_outline"]

      true ->
        []
        |> add_if(sil["weakEdgeFraction"] > @max_weak_edge, "faint_outline")
        |> add_if(sil["strayPixels"] > @max_stray * sil["area"], "broken_outline")
        |> add_if(
          sil["top"] <= 0 or sil["left"] <= 0 or sil["right"] >= panel["w"] - 1 or
            sil["bottom"] >= panel["h"] - 1,
          "touches_edge"
        )
        |> add_if(sil["width"] > @max_head_on_aspect * sil["height"], "not_head_on")
    end
  end

  @doc false
  # Adds the session reference, relative size, flags and notes.
  def judge(%{kind: "other"} = s, _refs), do: Map.merge(s, %{flags: [], notes: []})

  def judge(%{kind: "view"} = s, _refs) do
    {flags, notes, fill} = text_checks(s)
    flags = if s.panel, do: flags, else: ["no_panel" | flags]

    Map.merge(s, %{
      reference_width: nil,
      relative_width: nil,
      relative_height: nil,
      flags: flags,
      notes: ["extra view (no size measured)" | notes],
      fill: fill
    })
  end

  def judge(s, refs) do
    {_, baseline} = reference()

    session =
      Enum.filter(refs, &(abs(DateTime.diff(&1.taken_at, s.taken_at)) <= @session_seconds))

    {ref_w, ref_h, ref_flags, ref_notes} =
      case session do
        [] ->
          {baseline, nil, ["no_reference_shot"], [@no_reference_note]}

        _ ->
          w = median(Enum.map(session, & &1.width))
          h = median(Enum.map(session, & &1.height))

          {flags, notes} = camera_check(w, baseline)
          {w, h, flags, notes}
      end

    {text_flags, text_notes, fill} = text_checks(s)

    Map.merge(s, %{
      reference_width: ref_w * 1.0,
      relative_width: s.width && Float.round(s.width / ref_w, 4),
      relative_height: s.height && ref_h && Float.round(s.height / ref_h, 4),
      flags: Enum.uniq(outline_problems(s) ++ ref_flags ++ text_flags),
      notes:
        ref_notes ++
          if("not_head_on" in outline_problems(s),
            do: ["wider than a head-on view: camera rotated? import extra views with --view"],
            else: []
          ) ++ text_notes,
      fill: fill
    })
  end

  defp camera_check(w, baseline) do
    if abs(w - baseline) > @camera_tolerance,
      do:
        {["camera_changed"],
         ["reference horse is #{w} px wide this session (baseline #{baseline}): camera moved?"]},
      else: {[], []}
  end

  @doc """
  Previews imported before any reference-horse shot in their 3-hour window
  (`no_reference_shot`) are measured again once one exists: the reference
  width, relative size, flags and notes are updated in the database and in
  `screenshots.csv`. Nothing else changes (the review state stays, files
  are not moved). Run after every import, so the shot order no longer
  matters.
  """
  def remeasure_unreferenced(images, report \\ Report.new()) do
    refs = reference_shots([])
    {_, baseline} = reference()

    Repo.all(from s in Screenshot, where: s.kind == "preview" and not is_nil(s.width))
    |> Enum.filter(&("no_reference_shot" in &1.flags))
    |> Enum.reduce(report, fn s, report ->
      session =
        Enum.filter(refs, &(abs(DateTime.diff(&1.taken_at, s.taken_at)) <= @session_seconds))

      if session == [] do
        report
      else
        w = median(Enum.map(session, & &1.width))
        h = median(Enum.map(session, & &1.height))
        {camera_flags, camera_notes} = camera_check(w, baseline)

        s =
          s
          |> Ecto.Changeset.change(%{
            reference_width: w * 1.0,
            relative_width: Float.round(s.width / w, 4),
            relative_height: s.height && h && Float.round(s.height / h, 4),
            flags: Enum.uniq(List.delete(s.flags, "no_reference_shot") ++ camera_flags),
            notes:
              List.delete(s.notes, @no_reference_note) ++
                camera_notes ++ ["measured when a later reference shot arrived"]
          })
          |> Repo.update!()

        update_csv(images, s)

        report
        |> Report.count(:remeasured)
        |> Report.info(
          "#{s.file_name}: measured against a reference shot taken later (#{s.relative_width} x)"
        )
      end
    end)
  end

  defp update_csv(images, s) do
    path = Path.join(images, "screenshots.csv")

    if File.exists?(path) do
      file = Gorgon.Importer.CsvFile.read(path)

      case Enum.find(Gorgon.Importer.CsvFile.rows(file), fn {r, _} ->
             r && r["file"] == s.file_name
           end) do
        {row, idx} ->
          row =
            Map.merge(row, %{
              "reference_width" => to_string(s.reference_width),
              "relative_width" => to_string(s.relative_width),
              "relative_height" => s.relative_height && to_string(s.relative_height),
              "flags" => Enum.join(s.flags, " "),
              "notes" => Enum.join(s.notes, "; ")
            })

          file |> Gorgon.Importer.CsvFile.replace(idx, row) |> Gorgon.Importer.CsvFile.write()

        nil ->
          :ok
      end
    end
  end

  # Checks of what was read on screen against the registry, shared by
  # standard previews and extra views: {flags, notes, stats to fill}.
  defp text_checks(s) do
    text = s.text
    obs = s.horse && Registry.get_observation(s.horse.id)

    stat_diffs =
      for {stat, v} <- Enum.sort(text.stats),
          old = obs && Map.get(obs, String.to_atom(stat)),
          old != nil and old != v,
          do: "#{stat} #{v} on screen, #{old} recorded"

    breed_diff =
      obs && obs.breed_shown && text.breed && obs.breed_shown != text.breed &&
        "breed #{text.breed} on screen, #{obs.breed_shown} recorded"

    parent_notes = if s.horse, do: parent_notes(s.horse, text), else: []

    flags =
      []
      |> add_if(s.menu_open, "menu_open")
      |> add_if(s.horse == nil, "unknown_horse")
      |> add_if(text.missing != [], "stats_incomplete")
      |> add_if(stat_diffs != [], "stats_differ")
      |> add_if(breed_diff, "breed_differs")

    notes =
      stat_diffs ++
        List.wrap(breed_diff || []) ++
        parent_notes ++
        if(text.missing != [], do: ["not read: " <> Enum.join(text.missing, ", ")], else: []) ++
        if(s.horse == nil, do: ["no horse named #{text.name} in the registry"], else: [])

    {flags, notes, fillable(obs, text.stats)}
  end

  # Stats read on screen that the registry lacks.
  defp fillable(nil, _), do: %{}

  defp fillable(obs, stats),
    do: for({k, v} <- stats, Map.get(obs, String.to_atom(k)) == nil, into: %{}, do: {k, v})

  defp parent_notes(horse, text) do
    for {label, shown, id} <- [
          {"father", text.father, horse.sire_id},
          {"mother", text.mother, horse.dam_id}
        ],
        note = parent_note(label, shown, id),
        do: note
  end

  defp parent_note(_label, nil, _id), do: nil

  defp parent_note(label, shown, nil),
    do: "#{label} #{shown} on screen, none recorded"

  defp parent_note(label, shown, id) do
    recorded = Repo.get(Registry.Horse, id)

    if recorded && fold(recorded.name) != fold(shown),
      do: "#{label} #{shown} on screen, #{recorded.name} recorded"
  end

  defp median(xs) do
    xs = Enum.sort(xs)
    n = length(xs)

    if rem(n, 2) == 1,
      do: Enum.at(xs, div(n, 2)),
      else: (Enum.at(xs, div(n, 2) - 1) + Enum.at(xs, div(n, 2))) / 2
  end

  defp add_if(list, cond, flag), do: if(cond, do: list ++ [flag], else: list)

  # ---- writing -------------------------------------------------------------

  defp commit(s, existing, images, dir, trash?, dry?, report) do
    key =
      case s.kind do
        "preview" -> :previews
        "view" -> :extra_views
        _ -> :other_screenshots
      end

    report = Report.count(report, key)

    report = describe(s, report)

    if dry? do
      report
    else
      {crop_path, mask_path} = save_images(s, images)
      if existing, do: Repo.delete!(existing)
      Repo.insert!(record(s, crop_path, mask_path))
      if s.kind in ["preview", "view"], do: append_csv(images, s, crop_path)
      report = if s.review, do: report, else: fill_stats(s, report)
      maybe_trash(s, dir, trash?, report)
    end
  end

  defp describe(%{kind: "other"} = s, report),
    do: Report.info(report, "#{s.file_name}: not a stable preview")

  defp describe(s, report) do
    who = (s.horse && s.horse.name) || "#{s.text.name} (unknown)"

    size =
      if s.relative_width,
        do: " width #{s.width}px = #{s.relative_width} x reference",
        else: ""

    msg =
      "#{s.file_name}: #{who}, #{s.background || "no panel"}#{size}" <>
        if(s.flags == [], do: "", else: "; flags: #{Enum.join(s.flags, ", ")}")

    report = if s.flags == [], do: Report.info(report, msg), else: Report.warn(report, msg)
    Enum.reduce(s.notes, report, &Report.info(&2, "  " <> &1))
  end

  defp save_images(%{kind: kind, panel: panel} = s, images)
       when kind in ["preview", "view"] and panel != nil do
    date = Calendar.strftime(s.taken_at, "%Y-%m-%d")
    who = (s.horse && s.horse.name) || s.text.name || "unknown"
    slug = who |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "_") |> String.trim("_")
    suffix = if kind == "view", do: "_view", else: ""

    stem =
      Path.join([images, date, "#{slug}_#{Calendar.strftime(s.taken_at, "%H%M%S")}#{suffix}"])

    File.mkdir_p!(Path.dirname(stem))
    crop = copy_if(s.crop, stem <> ".jpg")
    mask = copy_if(s.mask, stem <> "_mask.png")
    {crop, mask}
  end

  defp save_images(_s, _images), do: {nil, nil}

  defp copy_if(nil, _), do: nil

  defp copy_if(src, dest) do
    if File.exists?(src), do: File.cp!(src, dest) && dest, else: nil
  end

  defp record(s, crop_path, mask_path) do
    %Screenshot{
      file_name: s.file_name,
      taken_at: s.taken_at,
      kind: s.kind,
      horse_id: s.horse && s.horse.id,
      background: s.background,
      panel: s.panel,
      silhouette: s.silhouette,
      width: s.width,
      height: s.height,
      reference_width: s[:reference_width],
      relative_width: s[:relative_width],
      relative_height: s[:relative_height],
      text: (s.kind in ["preview", "view"] && Map.drop(s.text, [:retry])) || nil,
      flags: s.flags,
      notes: s.notes,
      crop_path: crop_path,
      mask_path: mask_path,
      review: s[:review]
    }
  end

  defp append_csv(images, s, crop_path) do
    path = Path.join(images, "screenshots.csv")
    File.mkdir_p!(images)
    new? = not File.exists?(path)

    row =
      [
        s.file_name,
        DateTime.to_iso8601(s.taken_at),
        (s.horse && s.horse.name) || s.text.name,
        s.text.breed,
        s.background,
        s.width,
        s.height,
        s.reference_width,
        s.relative_width,
        s.relative_height
      ] ++
        Enum.map(PreviewText.stats(), &s.text.stats[&1]) ++
        [
          Enum.join(s.flags, " "),
          Enum.join(s.notes, "; "),
          crop_path && Path.relative_to(crop_path, images)
        ]

    lines = if new?, do: [@csv_columns, row], else: [row]
    File.write!(path, Enum.map(lines, &csv_line/1), [:append])
  end

  defp csv_line(cells) do
    Enum.map_join(cells, ",", fn
      nil ->
        ""

      v ->
        v = to_string(v)
        if v =~ ~r/[",\n]/, do: ~s("#{String.replace(v, ~s("), ~s(""))}"), else: v
    end) <> "\n"
  end

  defp fill_stats(%{fill: fill} = s, report) when map_size(fill) > 0 do
    attrs = Map.new(fill, fn {k, v} -> {String.to_atom(k), v} end)

    case Registry.upsert_observation(s.horse.id, attrs) do
      {:ok, _} ->
        report
        |> Report.count(:stats_filled, map_size(fill))
        |> Report.info(
          "  filled #{s.horse.name}: " <>
            Enum.map_join(Enum.sort(fill), ", ", fn {k, v} -> "#{k} #{v}" end) <>
            " (add them to horse_stats.csv to keep them)"
        )

      {:error, cs} ->
        Report.error(report, "#{s.horse.name}: #{inspect(cs.errors)}")
    end
  end

  defp fill_stats(_s, report), do: report

  defp maybe_trash(%{kind: kind, flags: []} = s, dir, true, report)
       when kind in ["preview", "view"] do
    case PreviewScan.trash(Path.join(dir, s.file_name)) do
      :ok ->
        Repo.update_all(from(x in Screenshot, where: x.file_name == ^s.file_name),
          set: [trashed: true]
        )

        Report.count(report, :moved_to_trash)

      {:error, e} ->
        Report.warn(report, "#{s.file_name}: could not move to Trash: #{e}")
    end
  end

  defp maybe_trash(_s, _dir, _trash?, report), do: report
end

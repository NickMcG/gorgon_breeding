defmodule Gorgon.Overlay do
  @moduledoc """
  What the overlay pages read and do. Every change goes through the tracking
  CSVs in config `:data_dir` (the source of truth): the row is written, the
  file is re-imported, and a `{:changed, what}` message goes out on PubSub
  so every open page refreshes.
  """

  import Ecto.Query

  alias Gorgon.Engine
  alias Gorgon.Engine.{Target, Timers}
  alias Gorgon.Importer.{MatingLog, Matings, Report, Stats, StatsLog}
  alias Gorgon.Registry
  alias Gorgon.Registry.Mating
  alias Gorgon.Repo

  @topic "gorgon:changed"

  def subscribe, do: Phoenix.PubSub.subscribe(Gorgon.PubSub, @topic)
  def broadcast(what), do: Phoenix.PubSub.broadcast(Gorgon.PubSub, @topic, {:changed, what})

  def data_dir, do: Application.get_env(:gorgon, :data_dir)
  def matings_path, do: Path.join(data_dir(), "matings.csv")
  def stats_path, do: Path.join(data_dir(), "horse_stats.csv")

  @doc "Local time, as the game clock Nick reads."
  def now, do: NaiveDateTime.local_now() |> NaiveDateTime.truncate(:second)

  @doc "A UTC time as local wall-clock time (the Mac's time zone, DST included)."
  def local(%DateTime{} = utc) do
    utc
    |> DateTime.to_naive()
    |> NaiveDateTime.to_erl()
    |> :calendar.universal_time_to_local_time()
    |> NaiveDateTime.from_erl!()
  end

  @doc """
  Matings in progress with their stage and countdown, horses still busy or
  recovering, and stable slots.
  """
  def status(now \\ now()) do
    rows =
      Repo.all(from m in Mating, preload: [:sire, :dam])
      |> Enum.map(fn m ->
        %{
          sire: m.sire && m.sire.name,
          dam: m.dam && m.dam.name,
          result: m.result,
          started_at: m.started_at,
          mated_on: m.mated_on
        }
      end)

    t = Timers.status(rows, now)
    active = length(Registry.list_horses(status: "active"))
    busy = Enum.count(t.open, &(&1.dam != nil))
    slots = Engine.free_slots(List.duplicate(nil, busy))
    cap = Engine.max_open_matings()

    %{
      now: now,
      open: t.open,
      ready: t.ready,
      horses: active,
      busy: busy,
      slots: slots,
      # The game's cap on open mating attempts plus pregnancies.
      open_matings: length(t.open),
      max_open_matings: cap,
      starts: slots |> min(cap - length(t.open)) |> max(0)
    }
  end

  @doc """
  Why `name` can't mate right now, or nil: `%{doing, until, ready}` where
  `doing` is `{:mating, partner}` (in a mating until `until`) or
  `:recovering`, and `ready` is when it can mate again (nil when unknown).
  """
  def busy(name, %{open: open, ready: ready, now: now}) do
    mating =
      Enum.find(open, fn m ->
        m.stage == :mating and name in [m.sire, m.dam] and
          (m.until == nil or NaiveDateTime.after?(m.until, now))
      end)

    cond do
      mating ->
        partner = if mating.sire == name, do: mating.dam, else: mating.sire
        %{doing: {:mating, partner}, until: mating.until, ready: ready[name]}

      ready[name] ->
        %{doing: :recovering, until: ready[name], ready: ready[name]}

      true ->
        nil
    end
  end

  @doc """
  For the collapsed strip: the soonest upcoming timer
  (`%{what, who, at}`: a mating ending, a foal due, a horse ready) and how
  many open matings need a result now (mating ended or foal due).
  """
  def next_timer(%{open: open, ready: ready, now: now}) do
    upcoming =
      for(
        m <- open,
        m.until && m.stage in [:mating, :pregnant],
        do: %{
          what: if(m.stage == :mating, do: "mating", else: "foal due"),
          who: m.dam,
          at: m.until
        }
      ) ++ for({name, at} <- ready, do: %{what: "ready", who: name, at: at})

    %{
      next:
        upcoming
        |> Enum.filter(&NaiveDateTime.after?(&1.at, now))
        |> Enum.min_by(& &1.at, NaiveDateTime, fn -> nil end),
      attention: Enum.count(open, &(&1.stage in [:awaiting_result, :due]))
    }
  end

  @doc "Records the start of a mating now (or at `at`)."
  def start_mating(sire, dam, at \\ now()),
    do: write_mating(%{sire: sire, dam: dam, result: "pending", started_at: at})

  @doc "Records a result: `pregnant`, `none` or `foal` (with an optional foal name)."
  def mating_result(sire, dam, result, foal \\ nil) when result in ~w(pregnant none foal) do
    foal = if foal in [nil, ""], do: nil, else: foal
    write_mating(%{sire: sire, dam: dam, result: result, foal: foal})
  end

  @doc """
  The formula's chances for a pair today (`%{success, male}`), or nil when a
  horse or its Virility/Fertility is unknown.
  """
  def expected_chances(sire, dam) do
    with %{} = s <- sire && Registry.get_horse_by_name(sire),
         %{} = d <- dam && Registry.get_horse_by_name(dam) do
      Engine.mating_chances(s, d)
    else
      _ -> nil
    end
  end

  @doc """
  Records the chances the game showed for a pair. If the pair has an open
  `pending` mating with no chances yet (started, chances not read), they go
  on that row; otherwise a `checked` row is added. Returns `{:ok, %{how,
  expected, misses}}` (`misses`: `[{"success" | "male", shown, formula}]`)
  or `{:error, message}`.
  """
  def record_chances(sire, dam, success, male, note \\ nil) do
    with {:ok, success} <- percent(success, "success"),
         {:ok, male} <- percent(male, "male"),
         {:ok, s} <- known(sire, "male"),
         {:ok, d} <- known(dam, "female") do
      open =
        Repo.one(
          from m in Mating,
            where:
              m.sire_id == ^s.id and m.dam_id == ^d.id and m.result == "pending" and
                is_nil(m.success_chance),
            limit: 1
        )

      note = if note in [nil, ""], do: nil, else: String.trim(note)

      attrs = %{
        sire: s.name,
        dam: d.name,
        result: if(open, do: "pending", else: "checked"),
        success_chance: success,
        male_chance: male,
        notes: note || if(open, do: nil, else: "read in game")
      }

      case write_mating(attrs) do
        {:ok, how, _row} ->
          expected = Engine.mating_chances(s, d)

          misses =
            for {name, shown, want} <- [
                  {"success", success, expected && expected.success},
                  {"male", male, expected && expected.male}
                ],
                want != nil,
                abs(shown - want) > 0.001,
                do: {name, shown, want}

          {:ok, %{how: how, on_open_mating: open != nil, expected: expected, misses: misses}}

        {:error, errors} ->
          {:error, Enum.map_join(errors, "; ", &elem(&1, 1))}
      end
    end
  end

  defp percent(v, label) do
    case v |> to_string() |> String.trim() |> String.trim_trailing("%") |> Float.parse() do
      {x, ""} when x >= 0 and x <= 100 -> {:ok, x}
      _ -> {:error, "#{label}: enter the percentage shown, e.g. 63.50"}
    end
  end

  defp known(name, sex) do
    case name && Registry.get_horse_by_name(name) do
      %{sex: ^sex} = h -> {:ok, h}
      _ -> {:error, "pick a #{if sex == "male", do: "sire", else: "dam"}"}
    end
  end

  defp write_mating(attrs) do
    {how, row} = MatingLog.record(matings_path(), attrs)
    report = Matings.import_file(matings_path(), Report.new())

    case Report.messages(report, :error) do
      [] ->
        broadcast(:matings)
        {:ok, how, row}

      errors ->
        {:error, errors}
    end
  end

  @doc """
  When suggested matings wait only for stable slots: which horses to
  release to make room (`Engine.stable(release: n)`: smallest loss first,
  never the last carrier of a wanted allele or headgear candidate). Horses
  in open matings, in the waiting matings and in config `keep_horses` are
  protected. `plan` is the
  look-ahead result (with `round_if_room`). Returns nil when nothing waits,
  else `%{waiting: [pair], needed, picks: [%{name, loss, ...}], short,
  visuals: %{name => %{height, coat}}}`.
  """
  def release_suggestion(plan, status) do
    room = (plan && plan[:round_if_room]) || []
    busy = MapSet.new(status.open, & &1.dam)
    waiting = Enum.reject(room, &MapSet.member?(busy, &1.dam))
    needed = length(waiting) - status.slots

    if waiting == [] or needed <= 0 do
      nil
    else
      case release_picks(needed, status, Enum.flat_map(waiting, &[&1.sire, &1.dam])) do
        {:ok, r} -> Map.merge(r, %{waiting: waiting, needed: needed})
        {:error, _} -> nil
      end
    end
  end

  @doc """
  The `n` best horses to release now, in order (`Engine.stable(release:
  n)`), never one in an open mating, in `extra` or in config `keep_horses`.
  `{:ok, %{picks, short, visuals, no_genome}}` or `{:error, reason}`
  (`no_genome`: active horses not ranked because no genes are exported).
  """
  def release_picks(n, status \\ status(), extra \\ []) do
    protect =
      Enum.flat_map(status.open, &[&1.sire, &1.dam]) ++
        extra ++ Application.get_env(:gorgon, :keep_horses, [])

    with {:ok, st} <- Engine.stable(release: n, protect: Enum.uniq(protect)) do
      {:ok,
       %{
         picks: st.release.picks,
         short: st.release.short,
         visuals: st.stats_status,
         no_genome: Gorgon.Overlay.Inbox.missing_genes()
       }}
    end
  end

  @doc "Marks a horse released today. The record stays (pedigree, fitting)."
  def release(name, date \\ NaiveDateTime.to_date(now())) do
    with {:ok, row} <- StatsLog.release(stats_path(), name, date) do
      Stats.import_file(stats_path(), Report.new())
      broadcast(:stats)
      {:ok, row}
    end
  end

  @doc """
  One horse: record, observation, genome progress, model prediction from its
  genome (for its shown breed), parents and foals.
  """
  def horse(name) do
    with %{} = h <- Registry.get_horse_by_name(name) do
      h = Repo.preload(h, [:sire, :dam])
      obs = Registry.get_observation(h.id)
      states = Registry.current_states(h.id)

      foals =
        Repo.all(
          from x in Gorgon.Registry.Horse,
            where: x.sire_id == ^h.id or x.dam_id == ^h.id,
            order_by: x.name
        )

      {target, prediction, score} =
        case Engine.target() do
          {:ok, t} ->
            breed = obs && obs.breed_shown
            params = Engine.params(t.model)

            pred =
              states && breed &&
                Gorgon.Engine.StatModel.predict(Gorgon.Species.Horse, params, states, breed)

            score =
              obs && breed == t.target.breed &&
                Target.score(Engine.observed_stats(Gorgon.Species.Horse, obs))

            {t.target, pred, score}

          _ ->
            {nil, nil, nil}
        end

      %{
        horse: h,
        observation: obs,
        states: states,
        foals: foals,
        prediction: prediction,
        score: score || nil,
        progress: target && states && Target.progress(Gorgon.Species.Horse, target, states),
        images: images(name)
      }
    end
  end

  # Saved crops for a horse (paths relative to the images folder), newest first.
  defp images(name) do
    dir = Application.get_env(:gorgon, :horse_images_dir)
    slug = name |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "_")

    if dir && File.dir?(dir) do
      Path.wildcard(Path.join([dir, "*", slug <> "_*.jpg"]))
      |> Enum.map(&Path.relative_to(&1, dir))
      |> Enum.sort(:desc)
    else
      []
    end
  end
end

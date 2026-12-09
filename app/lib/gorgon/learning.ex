defmodule Gorgon.Learning do
  @moduledoc """
  Phase 3: refits models from the registry. New fits are saved inactive and
  only used after Nick activates them (`mix gorgon.fit --activate ID`).
  """

  import Ecto.Query

  alias Gorgon.Engine
  alias Gorgon.Engine.{BreedRule, StatModel}
  alias Gorgon.Genetics.{Genome, Layout}
  alias Gorgon.Learning.{BreedOrder, FitArchive, StatFit, TraitFinder}
  alias Gorgon.Registry
  alias Gorgon.Registry.{ModelFit, Observation, TraitTrial}
  alias Gorgon.Repo

  @profile Gorgon.Species.Horse

  @doc "Every horse with a complete genome, a shown breed and recorded stats."
  def stat_dataset(profile \\ @profile) do
    for h <- Registry.list_horses(species: profile.name()),
        states = Registry.current_states(h.id),
        states && Genome.complete?(states),
        obs = Registry.get_observation(h.id),
        obs && obs.breed_shown,
        values = Map.new(Observation.stats(), &{&1, Map.get(obs, &1)}),
        Enum.any?(values, fn {_, v} -> v end) do
      %{
        horse: h.name,
        breed: obs.breed_shown,
        counts: StatModel.counts(profile, states, obs.breed_shown),
        values: values
      }
    end
  end

  @doc """
  Refit the stat model. Both weight variants are fitted and checked by
  leave-one-horse-out; the one with the lower out-of-sample error is proposed.
  Caps (known game limits, not fitted) carry over from the active fit.
  The proposed fit's `error` is its out-of-sample error, since that is what
  prediction ranges need.
  """
  def refit_stats(profile \\ @profile) do
    active = Engine.active_model(profile)
    caps = (active && active.params["caps"]) || %{}
    dataset = stat_dataset(profile)

    variants =
      for variant <- [:split, :single, :per_stat, :per_stat_single] do
        opts = [variant: variant, caps: caps]
        fit = StatFit.fit(dataset, opts)
        loo = StatFit.leave_one_out(dataset, opts)
        %{fit: fit, loo: loo}
      end

    best = Enum.min_by(variants, & &1.loo.error)

    active_error =
      active && StatFit.error(Engine.params(active), dataset, caps: caps)

    %{
      dataset: dataset,
      variants: variants,
      proposed: best,
      active: active,
      active_error_now: active_error
    }
  end

  @doc """
  Save the proposed fit as an inactive `model_fits` row, unless an existing
  fit already has identical parameters. Returns `{:ok, fit}` or `{:exists, fit}`.
  """
  def save_stats_fit(%{proposed: %{fit: fit, loo: loo}}, profile \\ @profile) do
    existing =
      Repo.all(from f in ModelFit, where: f.species == ^profile.name() and f.kind == "stats")

    case Enum.find(existing, &(&1.params == fit.params)) do
      %ModelFit{} = same ->
        {:exists, same}

      nil ->
        today = NaiveDateTime.to_date(NaiveDateTime.local_now())
        base = "#{today} refit #{fit.horses} horses (#{fit.variant} weights)"
        version = unique_version(base, Enum.map(existing, & &1.version))

        %ModelFit{
          species: profile.name(),
          kind: "stats",
          version: version,
          fitted_on: today,
          sample_size: fit.horses,
          values: fit.values,
          error: loo.error,
          params: fit.params,
          active: false,
          notes:
            "Least squares, floor/cap readings as bounds. In-sample error #{fit.error}; " <>
              "leave-one-horse-out error #{loo.error} over #{loo.predicted} values " <>
              "(used for prediction ranges)."
        }
        |> Repo.insert()
        |> archived()
    end
  end

  # Keep the fit archive in step with the database (see FitArchive).
  defp archived(result) do
    FitArchive.write()
    result
  end

  defp unique_version(base, taken) do
    Stream.iterate(1, &(&1 + 1))
    |> Stream.map(fn
      1 -> base
      n -> "#{base} ##{n}"
    end)
    |> Enum.find(&(&1 not in taken))
  end

  @doc """
  Every labelled horse with switch states, as `%{label, horse, counts}` where
  counts are `{known dominant-expressing, plus unknown}` per breed switch.
  Partial genomes (tracking snapshots) count: their unknowns widen the range.
  """
  def breed_dataset(profile \\ @profile) do
    layout = profile.layout()

    for h <- Registry.list_horses(species: profile.name()),
        states = Registry.current_states(h.id),
        states,
        obs = Registry.get_observation(h.id),
        obs && obs.breed_shown do
      counts =
        Map.new(profile.breeds(), fn b ->
          switch =
            layout
            |> Layout.chromosome_states(states, b.switch_chromosome)
            |> :binary.bin_to_list()

          known = Enum.count(switch, &BreedRule.expressed?(profile, &1))
          unknown = Enum.count(switch, &(&1 == ??))
          {b.name, {known, known + unknown}}
        end)

      %{label: obs.breed_shown, horse: h.name, counts: counts}
    end
  end

  @doc "Every breed priority order and threshold range consistent with the labelled horses."
  def refit_breeds(profile \\ @profile) do
    dataset = breed_dataset(profile)
    max = Layout.length_of(profile.layout(), hd(profile.breeds()).switch_chromosome)
    {orders, complete?} = BreedOrder.feasible_orders(dataset, max)

    %{
      dataset: dataset,
      orders: orders,
      complete?: complete?,
      summary: BreedOrder.summarize(orders),
      active: Engine.active_model(profile, "breeds")
    }
  end

  def save_breeds_fit(
        %{dataset: dataset, orders: orders, complete?: complete?},
        profile \\ @profile
      ) do
    params = %{
      "orders" => Enum.map(orders, fn o -> Enum.map(o, fn {b, lo, hi} -> [b, lo, hi] end) end),
      "complete" => complete?
    }

    existing =
      Repo.all(from f in ModelFit, where: f.species == ^profile.name() and f.kind == "breeds")

    case Enum.find(existing, &(&1.params == params)) do
      %ModelFit{} = same ->
        {:exists, same}

      nil ->
        today = NaiveDateTime.to_date(NaiveDateTime.local_now())
        base = "#{today} breed orders from #{length(dataset)} labelled horses"

        %ModelFit{
          species: profile.name(),
          kind: "breeds",
          version: unique_version(base, Enum.map(existing, & &1.version)),
          fitted_on: today,
          sample_size: length(dataset),
          values: length(dataset),
          params: params,
          active: false,
          notes:
            "#{length(orders)} feasible priority orders with threshold ranges " <>
              "(unknown switch positions may be either state)."
        }
        |> Repo.insert()
        |> archived()
    end
  end

  @doc "Orders from a breeds fit as `[[{breed, lo, hi}]]`."
  def breed_orders(%ModelFit{kind: "breeds", params: %{"orders" => orders}}),
    do: Enum.map(orders, fn o -> Enum.map(o, fn [b, lo, hi] -> {b, lo, hi} end) end)

  def breed_orders(_), do: nil

  @doc """
  One trial per horse for `trait`: its merged genome, whether the trait was
  present, and the position blocks the profile says the trait can use for
  that horse's breed. Contradicting trials for one horse are returned in
  `conflicts` and left out.
  """
  def trait_dataset(trait, profile \\ @profile) do
    by_horse =
      from(t in TraitTrial,
        where: t.trait == ^trait and t.species == ^profile.name(),
        preload: :horse
      )
      |> Repo.all()
      |> Enum.group_by(& &1.horse)

    {ok, conflicts} =
      Enum.split_with(by_horse, fn {_, ts} ->
        ts |> Enum.map(& &1.present) |> Enum.uniq() |> length() == 1
      end)

    trials =
      for {horse, [t | _]} <- ok, states = Registry.current_states(horse.id), states do
        obs = Registry.get_observation(horse.id)
        breed = obs && obs.breed_shown

        %{
          horse: horse.name,
          breed: breed,
          present: t.present,
          states: states,
          blocks: profile.trait_blocks(trait, breed)
        }
      end

    %{trials: trials, conflicts: Enum.map(conflicts, fn {h, _} -> h.name end)}
  end

  @doc """
  Trait pattern finder over the registry, plus which active horses carry the
  alleles each surviving single-position rule needs.
  """
  def find_trait(trait, opts \\ [], profile \\ @profile) do
    %{trials: trials, conflicts: conflicts} = trait_dataset(trait, profile)

    result =
      TraitFinder.run(
        trials,
        Keyword.put(opts, :mixed_expresses_dominant, profile.mixed_expresses_dominant?())
      )

    horses =
      for h <- Registry.list_horses(species: profile.name()),
          h.status == "active",
          states = Registry.current_states(h.id),
          states && Genome.complete?(states),
          do: h

    active = for h <- horses, do: {h.name, Registry.current_states(h.id)}
    sex = Map.new(horses, &{&1.name, &1.sex})

    singles =
      Enum.map(result.singles, fn %{rule: {:single, i, c}} = s ->
        carriers = for name <- TraitFinder.carriers(i, c, active), do: {name, sex[name]}
        Map.put(s, :carriers, carriers)
      end)

    Map.merge(result, %{singles: singles, conflicts: conflicts, trait: trait})
  end

  @doc "Make fit `id` the active one for its species and kind."
  def activate(id) do
    case Repo.get(ModelFit, id) do
      nil ->
        {:error, :not_found}

      fit ->
        Repo.transaction(fn ->
          from(f in ModelFit, where: f.species == ^fit.species and f.kind == ^fit.kind)
          |> Repo.update_all(set: [active: false])

          # Set by id: a changeset from the loaded struct would see no change
          # when the fit was already active, and leave it switched off.
          from(f in ModelFit, where: f.id == ^fit.id) |> Repo.update_all(set: [active: true])
          Repo.get!(ModelFit, fit.id)
        end)
        |> archived()
    end
  end

  def list_fits(profile \\ @profile) do
    Repo.all(
      from f in ModelFit,
        where: f.species == ^profile.name(),
        order_by: [f.kind, f.id]
    )
  end

  @doc "Inactive fits saved after the active one of their kind: waiting for approval."
  def pending_fits(profile \\ @profile) do
    fits = list_fits(profile)

    # (A `pattern = expr` line in `for` also filters on its value, so a kind
    # with no active fit is handled explicitly.)
    Enum.filter(fits, fn f ->
      active = Enum.find(fits, &(&1.active and &1.kind == f.kind))
      not f.active and (is_nil(active) or f.id > active.id)
    end)
  end

  @doc "One-line notices for the CLI, one per waiting fit."
  def pending_notices(profile \\ @profile) do
    for f <- pending_fits(profile) do
      "New #{f.kind} fit ##{f.id} (#{f.version}) is waiting for approval: " <>
        "review with `mix gorgon.fit --list`, use with `mix gorgon.fit --activate #{f.id}`."
    end
  end
end

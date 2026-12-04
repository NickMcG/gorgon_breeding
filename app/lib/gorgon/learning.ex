defmodule Gorgon.Learning do
  @moduledoc """
  Phase 3: refits models from the registry. New fits are saved inactive and
  only used after Nick activates them (`mix gorgon.fit --activate ID`).
  """

  import Ecto.Query

  alias Gorgon.Engine
  alias Gorgon.Engine.StatModel
  alias Gorgon.Genetics.Genome
  alias Gorgon.Learning.StatFit
  alias Gorgon.Registry
  alias Gorgon.Registry.{ModelFit, Observation}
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
        today = Date.utc_today()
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
    end
  end

  defp unique_version(base, taken) do
    Stream.iterate(1, &(&1 + 1))
    |> Stream.map(fn
      1 -> base
      n -> "#{base} ##{n}"
    end)
    |> Enum.find(&(&1 not in taken))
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

          fit |> Ecto.Changeset.change(active: true) |> Repo.update!()
        end)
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

    for f <- fits,
        not f.active,
        active = Enum.find(fits, &(&1.active and &1.kind == f.kind)),
        is_nil(active) or f.id > active.id,
        do: f
  end

  @doc "One-line notices for the CLI, one per waiting fit."
  def pending_notices(profile \\ @profile) do
    for f <- pending_fits(profile) do
      "New #{f.kind} fit ##{f.id} (#{f.version}) is waiting for approval: " <>
        "review with `mix gorgon.fit --list`, use with `mix gorgon.fit --activate #{f.id}`."
    end
  end
end

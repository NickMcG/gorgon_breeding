defmodule Gorgon.Engine do
  @moduledoc """
  Single-generation engine over the registry: predictions for a pair, saved
  predictions checked against the foal once it arrives, and a back-test over
  every foal with known parents.
  """

  import Ecto.Query

  alias Gorgon.Engine.{Expect, Lookahead, Plan, Predict, Stable, StatModel, Target}
  alias Gorgon.Genetics.{Genome, Offspring}
  alias Gorgon.Importer.Report
  alias Gorgon.Registry
  alias Gorgon.Registry.{Horse, ModelFit, Prediction}
  alias Gorgon.Repo

  @profile Gorgon.Species.Horse

  def active_model(profile \\ @profile, kind \\ "stats") do
    Repo.one(
      from f in ModelFit, where: f.species == ^profile.name() and f.kind == ^kind and f.active
    )
  end

  def params(%ModelFit{} = fit), do: StatModel.params(fit.params, fit.error)

  @doc "Feasible breed orders from the active breeds fit, or nil (profile rule only)."
  def breed_orders(profile \\ @profile),
    do: profile |> active_model("breeds") |> Gorgon.Learning.breed_orders()

  @doc "Pass-D priors from every complete genome in the registry."
  def priors(profile \\ @profile) do
    genomes =
      for h <- Registry.list_horses(species: profile.name()),
          s = Registry.current_states(h.id),
          s && Genome.complete?(s),
          do: s

    Offspring.priors(genomes, profile.layout().total)
  end

  @doc """
  Predict a foal of two horses by name. The result has string keys (as it is
  stored), so live and saved predictions read the same way.
  """
  def predict(sire_name, dam_name, opts \\ []) do
    profile = @profile

    with {:ok, sire} <- fetch(sire_name),
         {:ok, dam} <- fetch(dam_name),
         :ok <- check_sexes(sire, dam),
         {:ok, sire_states} <- states(sire),
         {:ok, dam_states} <- states(dam),
         %ModelFit{} = fit <- active_model(profile) || {:error, :no_model} do
      result =
        Predict.pair(
          profile,
          params(fit),
          sire_states,
          dam_states,
          opts
          |> Keyword.put_new(:priors, priors(profile))
          |> Keyword.put_new(:breed_orders, breed_orders(profile))
        )
        |> Map.put(:model_version, fit.version)
        |> Map.put(:mating, mating_chances(sire, dam))
        |> normalize()

      {:ok, %{sire: sire, dam: dam, model: fit, result: result}}
    end
  end

  @doc """
  The target genome for `breed` under the active fits, with every active
  horse's progress toward it and the alleles no active horse carries.
  Options: `:assume` (`[{index, :expressed | :recessive}]`).
  """
  def target(breed \\ "Standardbred", opts \\ []) do
    profile = @profile

    case active_model(profile) do
      nil ->
        {:error, :no_model}

      fit ->
        params = params(fit)

        target =
          Target.solve(profile, params, breed, Keyword.put(opts, :orders, breed_orders(profile)))

        horses = stable_genomes(profile)
        genomes = for h <- horses, do: {h.horse.name, h.states}

        rows =
          for h <- horses do
            breed_shown = h.observation && h.observation.breed_shown

            Map.merge(h, %{
              progress: Target.progress(profile, target, h.states),
              score: h.observation && Target.score(observed_stats(profile, h.observation)),
              predicted_score:
                breed_shown &&
                  Target.score(StatModel.predict(profile, params, h.states, breed_shown))
            })
          end

        {:ok,
         %{
           model: fit,
           target: target,
           horses: rows,
           availability: Target.availability(profile, params, target, genomes)
         }}
    end
  end

  @doc """
  Ranks every legal pair (active male x active female, both with a genome,
  mare not pregnant) by the expected score of the next foal toward the
  target. Options: `:breed`, `:samples`, `:seed`, `:sires`, `:dams` (name
  lists to restrict to), `:assume`.
  """
  def plan(opts \\ []) do
    profile = @profile
    breed = opts[:breed] || "Standardbred"

    with {:ok, t} <- target(breed, Keyword.take(opts, [:assume])) do
      pregnant = pregnant_dam_ids()
      horses = stable_genomes(profile)

      pick = fn sex, names ->
        for h <- horses,
            h.horse.sex == sex,
            names == nil or h.horse.name in names,
            do: %{
              name: h.horse.name,
              id: h.horse.id,
              states: h.states,
              virility: h.observation && h.observation.virility
            }
      end

      sires = pick.("male", opts[:sires])
      {busy, dams} = Enum.split_with(pick.("female", opts[:dams]), &(&1.id in pregnant))

      best =
        for h <- t.horses,
            h.score,
            h.observation.breed_shown == breed,
            reduce: %{} do
          acc ->
            Map.update(
              acc,
              h.horse.sex,
              {h.score, h.horse.name},
              &max(&1, {h.score, h.horse.name})
            )
        end

      rank_opts = [
        samples: opts[:samples],
        seed: opts[:seed],
        priors: priors(profile),
        breed_orders: breed_orders(profile),
        best: Map.new(best, fn {sex, {score, _}} -> {sex, score} end)
      ]

      slots = free_slots(busy)
      cap = max_open_matings()
      n_open = length(pregnant)

      base = %{
        best: best,
        pregnant: Enum.map(busy, & &1.name),
        slots: slots,
        open_matings: n_open,
        max_open_matings: cap,
        # Matings that can start now: a free slot and room under the cap each.
        starts: slots |> min(cap - n_open) |> max(0)
      }

      if opts[:ahead] do
        # Partners next round: every stable horse of each sex (pregnant mares
        # will have foaled by then).
        males = pick.("male", nil)
        females = pick.("female", nil)

        la =
          Lookahead.run(
            profile,
            params(t.model),
            t.target,
            sires,
            dams,
            males,
            females,
            rank_opts
            |> Keyword.put(:foals, opts[:foals])
            |> Keyword.put(:mares_per_round, max(min(base.slots, cap), 1))
          )

        {:ok,
         t
         |> Map.merge(base)
         |> Map.merge(%{
           pairs: la.pairs,
           round_value: la.round_value,
           mares_per_round: la.mares_per_round,
           mare_best: la.mare_best,
           foals: la.foals,
           round: Lookahead.round(la.pairs, base.starts),
           # What would start with unlimited stable slots (the open-mating cap
           # still applies): the matings a full stable is holding back.
           round_if_room: Lookahead.round(la.pairs, max(cap - n_open, 0))
         })}
      else
        pairs = Plan.rank(profile, params(t.model), t.target, sires, dams, rank_opts)
        {:ok, t |> Map.merge(base) |> Map.put(:pairs, pairs)}
      end
    end
  end

  @doc """
  What each active horse is worth to the program (`Gorgon.Engine.Stable`),
  and with `release: n` which `n` horses to release. Options: `:breed`,
  `:mares` (default config `stable_mares_per_round`), `:release`,
  `:allow_allele_loss`, `:protect` (names never chosen for release).
  """
  def stable(opts \\ []) do
    profile = @profile
    breed = opts[:breed] || "Standardbred"

    with {:ok, t} <- target(breed) do
      %{ctx: ctx, horses: horses, headgear: headgear} = stable_inputs(profile, t, breed)
      mares = opts[:mares] || Application.get_env(:gorgon, :stable_mares_per_round, 4)

      eval = Stable.evaluate(ctx, t.target, horses, mares: mares, headgear: headgear)

      release =
        opts[:release] &&
          Stable.release(ctx, t.target, horses, opts[:release],
            mares: mares,
            headgear: headgear,
            allow_allele_loss: opts[:allow_allele_loss],
            protect: opts[:protect]
          )

      pregnant = pregnant_dam_ids()

      {:ok,
       Map.merge(eval, %{
         target: t.target,
         model: t.model,
         release: release,
         slots: free_slots(pregnant),
         stats_status: stats_recorded()
       })}
    end
  end

  # Shared by stable/1 and hunt/2: the fast-estimate context, the active
  # horses with a sex and a genome, and the headgear candidate positions.
  defp stable_inputs(profile, t, breed) do
    params = params(t.model)

    %{
      params: params,
      ctx: Expect.context(profile, params, t.target, breed_orders(profile), priors(profile)),
      headgear: headgear_positions(profile),
      horses:
        for(
          h <- t.horses,
          h.horse.sex in ["male", "female"],
          do: %{
            name: h.horse.name,
            sex: h.horse.sex,
            breed: h.observation && h.observation.breed_shown,
            states: h.states,
            virility: h.observation && h.observation.virility,
            score: if(h.observation && h.observation.breed_shown == breed, do: h.score)
          }
        )
    }
  end

  @doc "Headgear candidate positions from config, as `[{index, :recessive}]`."
  def headgear_positions(profile \\ @profile) do
    for c <- Application.get_env(:gorgon, :headgear_candidates, []),
        {:ok, i} = Gorgon.Genetics.Layout.index_of_coord(profile.layout(), c),
        do: {i, :recessive}
  end

  @doc """
  Gene hunting: how an uncaptured horse's genome (`states`) would serve the
  program (`Gorgon.Engine.Hunt`), plus its likely breed and predicted stats.
  Options: `:sex` (nil = judge both ways), `:breed` (the breed shown; default
  the rule's guess), `:target` (default Standardbred), `:samples` (for the
  chance its best foal beats the best colt or filly), `:exclude` (active
  horse names to leave out, e.g. to judge a stable horse as if it were new).
  """
  def hunt(states, opts \\ []) do
    profile = @profile
    target_breed = opts[:target] || "Standardbred"

    with {:ok, t} <- target(target_breed) do
      inp = stable_inputs(profile, t, target_breed)
      excluded = opts[:exclude] || []
      inp = %{inp | horses: Enum.reject(inp.horses, &(&1.name in excluded))}

      missing =
        if excluded == [],
          do: t.availability.missing,
          else:
            Target.availability(
              profile,
              inp.params,
              t.target,
              for(h <- inp.horses, do: {h.name, h.states})
            ).missing

      mares = Application.get_env(:gorgon, :stable_mares_per_round, 4)

      counts =
        Map.new(
          profile.breeds(),
          &{&1.name, Gorgon.Engine.BreedRule.switch_count(profile, states, &1)}
        )

      guess = Gorgon.Engine.BreedRule.classify_counts(profile, counts, breed_orders(profile))
      breed = opts[:breed] || elem(guess, 0)
      stats = StatModel.predict(profile, inp.params, states, breed)

      result =
        Gorgon.Engine.Hunt.evaluate(
          inp.ctx,
          t.target,
          inp.horses,
          %{states: states, sex: opts[:sex]},
          mares: mares,
          headgear: inp.headgear,
          missing: missing,
          free_slots: free_slots(pregnant_dam_ids()),
          capture_gain: Application.get_env(:gorgon, :hunt_capture_gain, 5.0)
        )

      {:ok,
       Map.merge(result, %{
         target: t.target,
         breed_guess: guess,
         breed: breed,
         stats: stats,
         score: if(breed == target_breed, do: Target.score(stats)),
         beats: beats(profile, inp, t, target_breed, states, result, opts)
       })}
    end
  end

  @doc """
  Fold-in plan (`Gorgon.Engine.Fold`) for a donor: `{:horse, name}` (an
  active horse, judged against the others) or `{:genome, name, states, sex}`
  (e.g. a wild candidate). Runs the stable as it is (`today`) and, when one
  sex has no clarified anchor, with a hypothetical copy of the best anchor
  of that sex (`clarified`), to show what such a horse would save.
  Options: `:alleles` (`[{index, want}]`, default every wanted allele the
  donor carries that no other active horse does), `:target`, `:trials`,
  `:max_gens`, `:close`, `:anchor_ratio`, `:seed`.
  """
  def fold(donor, opts \\ []) do
    profile = @profile
    breed = opts[:target] || "Standardbred"

    with {:ok, t} <- target(breed),
         inp = stable_inputs(profile, t, breed),
         {:ok, d, others} <- fold_donor(inp.horses, donor),
         :ok <- if(d.sex in ["male", "female"], do: :ok, else: {:error, :no_sex}) do
      env = %{
        profile: profile,
        params: inp.params,
        target: t.target,
        orders: breed_orders(profile),
        priors: priors(profile),
        ctx: inp.ctx
      }

      unique = Gorgon.Engine.Fold.unique_alleles(t.target, d.states, others)
      alleles = opts[:alleles] || unique
      run_opts = Keyword.take(opts, [:trials, :max_gens, :close, :anchor_ratio, :seed])

      with :ok <-
             if(alleles == [] and opts[:alleles] == nil, do: {:error, :nothing_unique}, else: :ok),
           {:ok, today} <- Gorgon.Engine.Fold.run(env, d, others, alleles, run_opts) do
        clarified =
          case {today.keep, today.anchors} do
            {[_], anchors} ->
              lacking = if today.keep == ["female"], do: "female", else: "male"
              best = Enum.find(others, &(&1.name == anchors[opposite_sex(lacking)].name))
              extra = Gorgon.Engine.Fold.clone(best, lacking)

              case Gorgon.Engine.Fold.run(env, d, others, alleles, [extra: [extra]] ++ run_opts) do
                {:ok, r} -> Map.put(r, :hypothetical, extra.name)
                _ -> nil
              end

            _ ->
              nil
          end

        {:ok,
         %{
           donor: Map.take(d, [:name, :sex]),
           unique: unique,
           alleles: alleles,
           today: today,
           clarified: clarified,
           target: t.target,
           model: t.model
         }}
      end
    end
  end

  defp opposite_sex("male"), do: "female"
  defp opposite_sex("female"), do: "male"

  defp fold_donor(horses, {:horse, name}) do
    case Enum.split_with(horses, &(&1.name == name)) do
      {[d], others} -> {:ok, d, others}
      _ -> {:error, {:not_found, name}}
    end
  end

  defp fold_donor(horses, {:genome, name, states, sex}),
    do:
      {:ok, %{name: name, sex: sex, states: states, virility: nil, breed: nil, score: nil},
       horses}

  # The chance the candidate's best mating gives a target-breed foal that
  # beats the best recorded colt / filly (Plan.rank on that one pair).
  defp beats(profile, inp, t, breed, states, %{best: {_, partner}, sex: sex}, opts)
       when is_binary(partner) do
    other = Enum.find(inp.horses, &(&1.name == partner))
    me = %{name: "(candidate)", states: states, virility: nil}
    {sires, dams} = if sex == "male", do: {[me], [other]}, else: {[other], [me]}

    best =
      for h <- inp.horses, h.score, h.breed == breed, reduce: %{} do
        acc -> Map.update(acc, h.sex, h.score, &max(&1, h.score))
      end

    [pair] =
      Plan.rank(profile, inp.params, t.target, sires, dams,
        samples: opts[:samples] || 1_000,
        priors: priors(profile),
        breed_orders: breed_orders(profile),
        best: best
      )

    Map.take(pair, [:value, :p_breed, :mean_score, :p_better])
  end

  defp beats(_, _, _, _, _, _, _), do: nil

  # Name -> whether horse_stats.csv-style visuals (height, coat) are recorded.
  defp stats_recorded do
    for h <- Registry.list_horses(status: "active"), into: %{} do
      o = Registry.get_observation(h.id)
      {h.name, %{height: o && o.height_relation, coat: o && o.coat}}
    end
  end

  @doc """
  Free stable slots for new foals: slots in game, minus those holding
  animals outside the program, minus active horses, minus foals on the way.
  """
  def free_slots(pregnant) do
    total = Application.get_env(:gorgon, :stable_slots, 24)
    reserved = Application.get_env(:gorgon, :reserved_slots, 0)
    active = length(Registry.list_horses(status: "active"))
    total - reserved - active - length(pregnant)
  end

  @doc "The game's cap on mating attempts plus pregnancies open at once."
  def max_open_matings, do: Application.get_env(:gorgon, :max_open_matings, 5)

  defp pregnant_dam_ids do
    Repo.all(
      from m in Gorgon.Registry.Mating,
        where: m.result in ["pregnant", "pending"],
        select: m.dam_id
    )
  end

  @doc "Active horses with a genome: `%{horse, states, observation}`."
  def stable_genomes(profile \\ @profile) do
    for h <- Registry.list_horses(species: profile.name(), status: "active"),
        s = Registry.current_states(h.id),
        s != nil,
        do: %{horse: h, states: s, observation: Registry.get_observation(h.id)}
  end

  @doc "A horse's recorded stats as `%{stat => value}` (nil when not recorded)."
  def observed_stats(profile \\ @profile, obs),
    do: Map.new(profile.stats(), &{&1, Map.get(obs, &1)})

  @doc "The game's mating chances for a pair, from their recorded Virility/Fertility."
  def mating_chances(sire, dam) do
    v = Registry.get_observation(sire.id)
    f = Registry.get_observation(dam.id)
    Gorgon.Engine.Mating.chances(v && v.virility, f && f.virility)
  end

  def save_prediction(%{sire: sire, dam: dam, model: fit, result: result}) do
    Repo.insert(%Prediction{
      sire_id: sire.id,
      dam_id: dam.id,
      model_fit_id: fit.id,
      result: result
    })
  end

  @doc """
  Links saved predictions to foals of the same pair imported after the
  prediction was made, and records how the guess did.
  """
  def validate_predictions(report \\ Report.new()) do
    pending = Repo.all(from p in Prediction, where: is_nil(p.foal_id), order_by: p.inserted_at)

    Enum.reduce(pending, report, fn pred, report ->
      linked = Repo.all(from p in Prediction, where: not is_nil(p.foal_id), select: p.foal_id)

      foal =
        Repo.one(
          from h in Horse,
            where:
              h.sire_id == ^pred.sire_id and h.dam_id == ^pred.dam_id and
                h.inserted_at >= ^pred.inserted_at and
                h.id not in ^linked,
            order_by: h.inserted_at,
            limit: 1
        )

      with %Horse{} <- foal,
           obs when not is_nil(obs) and not is_nil(obs.breed_shown) <-
             Registry.get_observation(foal.id) do
        outcome = outcome(pred.result, obs)

        pred
        |> Ecto.Changeset.change(
          foal_id: foal.id,
          outcome: outcome,
          validated_at: DateTime.utc_now(:second)
        )
        |> Repo.update!()

        report
        |> Report.count(:predictions_validated)
        |> Report.info("prediction for #{foal.name}: " <> describe(outcome))
      else
        _ -> report
      end
    end)
  end

  @doc """
  Predicts every foal that has recorded parents, from the parents' genomes,
  and compares with what the game showed. Also reports the stat model's error
  on the foal's own genome (no inheritance uncertainty).
  """
  def backtest(opts \\ []) do
    profile = @profile
    {fit, opts} = Keyword.pop(opts, :fit)
    fit = fit || active_model(profile)
    params = params(fit)
    priors = priors(profile)
    orders = breed_orders(profile)

    from(h in Horse,
      where: not is_nil(h.sire_id) and not is_nil(h.dam_id),
      preload: [:sire, :dam],
      order_by: h.name
    )
    |> Repo.all()
    |> Enum.flat_map(fn foal ->
      with {:ok, s} <- states(foal.sire),
           {:ok, d} <- states(foal.dam),
           {:ok, own} <- states(foal),
           obs when not is_nil(obs) and not is_nil(obs.breed_shown) <-
             Registry.get_observation(foal.id) do
        result =
          Predict.pair(
            profile,
            params,
            s,
            d,
            opts |> Keyword.put(:priors, priors) |> Keyword.put_new(:breed_orders, orders)
          )
          |> normalize()

        from_genome = StatModel.predict(profile, params, own, obs.breed_shown)

        [
          %{
            foal: foal.name,
            sire: foal.sire.name,
            dam: foal.dam.name,
            outcome: outcome(result, obs),
            from_genome: Map.new(from_genome, fn {k, v} -> {Atom.to_string(k), v} end),
            conflicts: Gorgon.Genetics.Parentage.conflict_count(own, s, d)
          }
        ]
      else
        _ -> []
      end
    end)
  end

  @doc "Totals over `backtest/1` rows: foals, right guesses, stats inside range, mean abs error."
  def backtest_summary(rows) do
    compared = for r <- rows, {_, s} <- r.outcome["stats"], Map.has_key?(s, "inside"), do: s

    %{
      foals: length(rows),
      guess_right: Enum.count(rows, & &1.outcome["guess_correct"]),
      inside: Enum.count(compared, & &1["inside"]),
      compared: length(compared),
      mae:
        if(compared == [],
          do: nil,
          else: Float.round(Enum.sum(Enum.map(compared, &abs(&1["error"]))) / length(compared), 1)
        )
    }
  end

  @doc "Compare a (string-keyed) prediction result with an observation."
  def outcome(result, obs) do
    actual = obs.breed_shown
    breeds = result["breeds"]
    entry = Enum.find(breeds, &(&1["name"] == actual))

    stats =
      for {stat, s} <- result["stats"], into: %{} do
        value = Map.get(obs, String.to_existing_atom(stat))

        {stat,
         if is_nil(value) or is_nil(s["mean"]) do
           %{"actual" => value, "mean" => s["mean"]}
         else
           %{
             "actual" => value,
             "mean" => s["mean"],
             "error" => value - s["mean"],
             "inside" => value >= s["p10"] and value <= s["p90"]
           }
         end}
      end

    %{
      "breed_actual" => actual,
      "p_actual" => (entry && entry["p"]) || 0.0,
      "guess" => result["guess"]["name"],
      "guess_basis" => result["guess"]["basis"],
      "guess_correct" => result["guess"]["name"] == actual,
      "stats" => stats
    }
  end

  def describe(outcome) do
    compared = for {_, s} <- outcome["stats"], Map.has_key?(s, "inside"), do: s
    inside = Enum.count(compared, & &1["inside"])

    "breed #{outcome["breed_actual"]} (guess #{outcome["guess"]} [#{outcome["guess_basis"]}], " <>
      "P=#{Float.round(outcome["p_actual"] * 1.0, 2)}), stats inside 10-90% range #{inside}/#{length(compared)}"
  end

  defp fetch(name) do
    case Registry.get_horse_by_name(name) do
      nil -> {:error, {:unknown_horse, name}}
      horse -> {:ok, horse}
    end
  end

  defp check_sexes(%{sex: "female"} = s, _), do: {:error, {:wrong_sex, s.name, "sire"}}
  defp check_sexes(_, %{sex: "male"} = d), do: {:error, {:wrong_sex, d.name, "dam"}}
  defp check_sexes(_, _), do: :ok

  defp states(horse) do
    case Registry.current_states(horse.id) do
      nil -> {:error, {:no_genome, horse.name}}
      s -> {:ok, s}
    end
  end

  defp normalize(result), do: result |> Jason.encode!() |> Jason.decode!()
end

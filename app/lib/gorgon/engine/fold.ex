defmodule Gorgon.Engine.Fold do
  @moduledoc """
  Fold-in planner (species-generic): how to bring a donor horse's wanted
  alleles (usually ones no stable horse carries) into the clarified line by
  back-crossing, and how long it takes. Simulated, seeded, so results repeat.

  Design (Nick, 2026-12-11):

    * **Anchors**: per sex, the target-breed horse with the best recorded
      score. An anchor is *clarified* when its score is at least
      `anchor_ratio` (default 0.9) x the best score of either sex. A carrier
      foal is worth keeping only if the opposite sex has a clarified anchor
      to breed it back to; today that means fillies only (back to 197).
    * **Generation 1**: donor x the opposite-sex horse whose foal has the
      best expected value (`Expect.pair/3`).
    * **Later generations**: the kept carrier x the clarified anchor of the
      opposite sex.
    * **Keep rule**: each generation, foals are drawn until one is of a kept
      sex and carries every folded allele (at least one copy). The first such
      foal is kept (a qualifying foal is rare, so there is little choice).
    * **Done** when the kept carrier is the target breed and its predicted
      score is at least `close` (default 0.95) x the best recorded score.
      Stops after `max_gens` (default 6) generations, or a generation that
      needs more than `max_draws` foals (the trial fails).
    * **Recessive alleles** express only with two copies, so after a trial is
      done they need one more explicit step: a second carrier of the
      opposite sex from the last pair, then carrier x carrier until a foal
      shows every folded recessive (R/R) and carries the rest.

  Time per foal: a mating attempt succeeds with the game's chance `s`; a
  success costs 3 h 24 min + 3 days + 2 h 38 min, a failure 6 h 2 min, so a
  foal takes 3 days + 6 h 2 min / s on average. One carrier breeds one foal
  at a time (a carrier colt could cover several mares at once, but there is
  only one clarified mare to cover, if any).

  Scenarios: `scenarios/…` runs the stable as it is and, for comparison,
  with a hypothetical clarified horse of the sex that lacks one (a copy of
  the best anchor's genome): what a 197-level mare would be worth.
  """

  alias Gorgon.Engine.{BreedRule, Expect, Mating, StatModel, Target}
  alias Gorgon.Genetics.{Layout, Offspring}
  alias Gorgon.Learning.BreedOrder

  @gestation_h 72.0
  @attempt_h 6 + 2 / 60

  @defaults [
    trials: 200,
    max_gens: 6,
    max_draws: 400,
    close: 0.95,
    anchor_ratio: 0.9,
    seed: 1
  ]

  @doc """
  Plans a fold-in. `env`: `%{profile, params, target, orders, priors, ctx}`
  (`ctx` from `Expect.context/5`). `donor`: `%{name, sex, states, virility}`.
  `horses`: active horses `%{name, sex, breed, states, virility, score}`
  (the donor left out). `alleles`: `[{index, want}]` to fold in. Options:
  see the module doc, plus `:extra` (hypothetical horses added as anchors).
  """
  def run(env, donor, horses, alleles, opts \\ []) do
    opts = Keyword.merge(@defaults, Enum.reject(opts, fn {_, v} -> is_nil(v) end))
    horses = horses ++ (opts[:extra] || [])
    breed = env.target.breed

    best_score =
      horses
      |> Enum.filter(&(&1.score && &1.breed == breed))
      |> Enum.map(& &1.score)
      |> Enum.max(fn -> nil end)

    anchors = anchors(horses, breed, best_score, opts[:anchor_ratio])

    keep =
      for {sex, a} <- [{"female", anchors["male"]}, {"male", anchors["female"]}],
          a && a.clarified,
          do: sex

    cond do
      alleles == [] ->
        {:error, :no_alleles}

      best_score == nil ->
        {:error, :no_scores}

      keep == [] ->
        {:error, :no_clarified_anchor}

      true ->
        first = first_partner(env, donor, horses)

        if first == nil do
          {:error, {:no_partner, opposite(donor.sex)}}
        else
          setup = %{
            env: env,
            alleles: alleles,
            recessive: for({i, :recessive} <- alleles, do: i),
            anchors: anchors,
            keep: keep,
            first: first,
            bar: opts[:close] * best_score,
            breed: breed,
            switches:
              Map.new(env.profile.breeds(), fn b ->
                {b.name, Layout.range(env.profile.layout(), b.switch_chromosome)}
              end),
            opts: opts
          }

          rng = :rand.seed_s(:exsss, {opts[:seed], 23, 41})

          {trials, _rng} =
            Enum.map_reduce(1..opts[:trials], rng, fn _, rng -> trial(setup, donor, rng) end)

          {:ok, summarize(setup, donor, trials)}
        end
    end
  end

  @doc "Wanted alleles `donor_states` carries that no genome in `others` carries."
  def unique_alleles(target, donor_states, others) do
    for i <- target.stat_positions ++ target.switch.positions,
        want = target.want[i],
        Target.carries?(want, :binary.at(donor_states, i)),
        not Enum.any?(others, &Target.carries?(want, :binary.at(&1.states, i))),
        do: {i, want}
  end

  @doc "A hypothetical horse of `sex`: a copy of `horse` (genome and stats)."
  def clone(horse, sex), do: %{horse | name: "(#{horse.name}-level #{label(sex)})", sex: sex}

  defp label("female"), do: "mare"
  defp label("male"), do: "stallion"

  # Best recorded target-breed horse per sex, and whether it is clarified.
  defp anchors(horses, breed, best, ratio) do
    for sex <- ["male", "female"], into: %{} do
      a =
        horses
        |> Enum.filter(&(&1.sex == sex and &1.breed == breed and &1.score))
        |> Enum.max_by(& &1.score, fn -> nil end)

      {sex, a && Map.put(a, :clarified, a.score >= ratio * best)}
    end
  end

  defp first_partner(env, donor, horses) do
    horses
    |> Enum.filter(&(&1.sex == opposite(donor.sex)))
    |> Enum.max_by(
      &Expect.pair(env.ctx, sire_dam(donor, &1) |> elem(0), sire_dam(donor, &1) |> elem(1)).value,
      fn -> nil end
    )
  end

  defp opposite("male"), do: "female"
  defp opposite("female"), do: "male"

  defp sire_dam(%{sex: "male"} = a, b), do: {a.states, b.states}
  defp sire_dam(a, b), do: {b.states, a.states}

  # One trial: generations until done, the generation cap, or a failure.
  defp trial(s, donor, rng) do
    carrier = Map.merge(donor, %{gen: 0})
    gen(s, carrier, s.first, 1, [], rng)
  end

  defp gen(s, carrier, partner, n, steps, rng) do
    {sire, dam} = if carrier.sex == "male", do: {carrier, partner}, else: {partner, carrier}
    {p_male, p_success} = chances(s, sire, dam)

    case draw_until(s, sire, dam, p_male, keep_check(s), rng) do
      {:fail, draws, rng} ->
        step = %{
          gen: n,
          sire: sire.name,
          dam: dam.name,
          draws: draws,
          days: days(draws, p_success)
        }

        {%{steps: Enum.reverse([Map.put(step, :failed, true) | steps]), done: false}, rng}

      {:ok, foal, draws, rng} ->
        score = score(s, foal.states)
        {breed, rng} = breed_of(s, foal.states, rng)

        step = %{
          gen: n,
          sire: sire.name,
          dam: dam.name,
          draws: draws,
          days: days(draws, p_success),
          sex: foal.sex,
          breed: breed,
          score: score
        }

        done = breed == s.breed and score >= s.bar
        steps = [step | steps]

        cond do
          done ->
            {cross, rng} = intercross(s, sire, dam, foal, rng)
            {%{steps: Enum.reverse(steps), done: true, intercross: cross}, rng}

          n >= s.opts[:max_gens] ->
            {%{steps: Enum.reverse(steps), done: false}, rng}

          true ->
            kept = %{
              name: "carrier G#{n}",
              sex: foal.sex,
              states: foal.states,
              virility: virility(s, foal.states, breed)
            }

            gen(s, kept, s.anchors[opposite(foal.sex)], n + 1, steps, rng)
        end
    end
  end

  # What a kept foal needs: a kept sex and every folded allele carried.
  defp keep_check(s), do: %{sexes: s.keep, positions: carry_checks(s)}

  defp carry_checks(s), do: for({i, w} <- s.alleles, do: {i, &Target.carries?(w, &1)})

  # Recessive alleles: a second carrier of the opposite sex from the same
  # pair, then carrier x carrier until a foal shows them all.
  defp intercross(%{recessive: []}, _sire, _dam, _foal, rng), do: {nil, rng}

  defp intercross(s, sire, dam, foal, rng) do
    {p_male, p_success} = chances(s, sire, dam)
    want_sex = opposite(foal.sex)

    sib = %{sexes: [want_sex], positions: carry_checks(s)}

    case draw_until(s, sire, dam, p_male, sib, rng) do
      {:fail, d1, rng} ->
        {%{failed: true, sibling_draws: d1, days: days(d1, p_success)}, rng}

      {:ok, sib, d1, rng} ->
        a = %{states: foal.states, sex: foal.sex, name: "carrier", virility: nil}
        b = %{states: sib.states, sex: sib.sex, name: "sibling", virility: nil}
        {x_sire, x_dam} = if a.sex == "male", do: {a, b}, else: {b, a}
        {xm, xs} = chances(s, x_sire, x_dam)

        shows = %{
          sexes: ["male", "female"],
          positions:
            for(
              {i, w} <- s.alleles,
              do: {i, if(w == :recessive, do: &(&1 == ?R), else: &Target.carries?(w, &1))}
            )
        }

        case draw_until(s, x_sire, x_dam, xm, shows, rng) do
          {:fail, d2, rng} ->
            {%{
               failed: true,
               sibling_draws: d1,
               draws: d2,
               days: days(d1, p_success) + days(d2, xs)
             }, rng}

          {:ok, f, d2, rng} ->
            {breed, rng} = breed_of(s, f.states, rng)
            score = score(s, f.states)

            {%{
               failed: false,
               sibling_draws: d1,
               draws: d2,
               days: days(d1, p_success) + days(d2, xs),
               breed: breed,
               score: score
             }, rng}
        end
    end
  end

  # Draws foals of sire x dam until one passes `check` (`%{sexes,
  # positions: [{index, fun(state)}]}`). Sex and the checked positions are
  # drawn first; the rest of the genome only for a foal that passes
  # (positions are independent, so this is exact and much faster).
  defp draw_until(s, sire, dam, p_male, check, rng, n \\ 1) do
    if n > s.opts[:max_draws] do
      {:fail, n - 1, rng}
    else
      {u, rng} = :rand.uniform_s(rng)
      sex = if u < p_male, do: "male", else: "female"

      if sex in check.sexes do
        {drawn, rng} =
          Enum.map_reduce(check.positions, rng, fn {i, _}, rng ->
            {c, rng} = child(s, sire.states, dam.states, i, rng)
            {{i, c}, rng}
          end)

        if Enum.all?(Enum.zip(check.positions, drawn), fn {{_, ok?}, {_, c}} -> ok?.(c) end) do
          {states, rng} = foal(s, sire.states, dam.states, Map.new(drawn), rng)
          {:ok, %{sex: sex, states: states}, n, rng}
        else
          draw_until(s, sire, dam, p_male, check, rng, n + 1)
        end
      else
        draw_until(s, sire, dam, p_male, check, rng, n + 1)
      end
    end
  end

  defp foal(s, sire, dam, fixed, rng) do
    {chars, rng} =
      Enum.map_reduce(0..(byte_size(sire) - 1), rng, fn i, rng ->
        case fixed do
          %{^i => c} -> {c, rng}
          _ -> child(s, sire, dam, i, rng)
        end
      end)

    {List.to_string(chars), rng}
  end

  defp child(s, sire, dam, i, rng) do
    prior = elem(s.env.priors, i)
    {u1, rng} = :rand.uniform_s(rng)
    {u2, rng} = :rand.uniform_s(rng)
    a = u1 < Offspring.pass_d(:binary.at(sire, i), prior)
    b = u2 < Offspring.pass_d(:binary.at(dam, i), prior)
    {if(a and b, do: ?D, else: if(a or b, do: ?x, else: ?R)), rng}
  end

  # Breed of a genome: certain under every feasible order, else the order of
  # one drawn at random (as `Predict` does).
  defp breed_of(s, states, rng) do
    counts =
      Map.new(s.switches, fn {b, ps} ->
        {b, Enum.count(ps, &BreedRule.expressed?(s.env.profile, :binary.at(states, &1)))}
      end)

    case BreedRule.classify_counts(s.env.profile, counts, s.env.orders) do
      {b, :guess} when is_list(s.env.orders) and s.env.orders != [] ->
        {u, rng} = :rand.uniform_s(length(s.env.orders), rng)
        {BreedOrder.mid_breed(Enum.at(s.env.orders, u - 1), counts) || b, rng}

      {b, _} ->
        {b, rng}
    end
  end

  defp score(s, states),
    do: Target.score(StatModel.predict(s.env.profile, s.env.params, states, s.breed))

  defp virility(s, states, breed),
    do: StatModel.predict(s.env.profile, s.env.params, states, breed)[:virility]

  # {P(male), P(success)}: from recorded (or predicted) Virility/Fertility;
  # 50/50 and 0.5 success when either is unknown.
  defp chances(s, sire, dam) do
    v = sire.virility || virility(s, sire.states, s.breed)
    f = dam.virility || virility(s, dam.states, s.breed)

    case Mating.chances(v, f) do
      %{success: su, male: m} -> {m / 100, max(su, 1.0) / 100}
      nil -> {0.5, 0.5}
    end
  end

  @doc "Expected days for `foals` foals at success chance `p` (one at a time)."
  def days(foals, p), do: foals * (@gestation_h + @attempt_h / p) / 24

  defp summarize(s, donor, trials) do
    n = length(trials)
    done = Enum.filter(trials, & &1.done)

    gens =
      for g <- 1..s.opts[:max_gens] do
        reached = for t <- trials, step = Enum.find(t.steps, &(&1.gen == g)), do: step
        kept = Enum.reject(reached, &Map.get(&1, :failed))

        %{
          gen: g,
          reached: length(reached) / n,
          failed: Enum.count(reached, &Map.get(&1, :failed)) / n,
          done_by: Enum.count(done, &(length(&1.steps) <= g)) / n,
          foals: mean(Enum.map(reached, & &1.draws)),
          days: mean(Enum.map(reached, & &1.days)),
          score: mean(Enum.map(kept, & &1.score)),
          p_breed: share(kept, &(&1.breed == s.breed)),
          p_female: share(kept, &(&1.sex == "female")),
          pair: pair_label(g, donor, s, reached)
        }
      end
      |> Enum.filter(&(&1.reached > 0))

    total_days = Enum.map(done, fn t -> Enum.sum(Enum.map(t.steps, & &1.days)) end)
    crosses = for t <- done, c = t[:intercross], do: c

    %{
      donor: donor.name,
      donor_sex: donor.sex,
      alleles: s.alleles,
      anchors:
        Map.new(s.anchors, fn {sex, a} -> {sex, a && Map.take(a, [:name, :score, :clarified])} end),
      keep: s.keep,
      first_partner: s.first.name,
      bar: s.bar,
      trials: n,
      gens: gens,
      p_done: length(done) / n,
      days: percentiles(total_days),
      gens_done: percentiles(Enum.map(done, &length(&1.steps))),
      intercross:
        crosses != [] &&
          %{
            p_ok: share(crosses, &(not &1.failed)),
            sibling_foals: mean(Enum.map(crosses, & &1.sibling_draws)),
            foals: mean(for(c <- crosses, d = c[:draws], do: d)),
            days: mean(Enum.map(crosses, & &1.days)),
            score: mean(for(c <- crosses, not c.failed, do: c.score)),
            p_breed: share(Enum.reject(crosses, & &1.failed), &(&1.breed == s.breed))
          }
    }
  end

  defp pair_label(1, donor, s, _), do: pair_names(donor.sex, donor.name, s.first.name)

  # The carrier's sex varies by trial: name the anchor(s) it goes back to.
  defp pair_label(_g, _donor, s, _reached) do
    s.keep
    |> Enum.map(fn sex -> pair_names(sex, "carrier", s.anchors[opposite(sex)].name) end)
    |> Enum.join(" or ")
  end

  defp pair_names("male", carrier, partner), do: "#{carrier} x #{partner}"
  defp pair_names("female", carrier, partner), do: "#{partner} x #{carrier}"

  defp mean([]), do: nil
  defp mean(xs), do: Enum.sum(xs) / length(xs)

  defp share([], _f), do: nil
  defp share(xs, f), do: Enum.count(xs, f) / length(xs)

  defp percentiles([]), do: nil

  defp percentiles(xs) do
    sorted = Enum.sort(xs)
    k = length(sorted)
    pick = fn q -> Enum.at(sorted, min(k - 1, trunc(q * k))) end
    %{p10: pick.(0.1), p50: pick.(0.5), p90: pick.(0.9), mean: mean(sorted)}
  end
end

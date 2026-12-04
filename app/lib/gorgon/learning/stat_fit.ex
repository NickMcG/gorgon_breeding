defmodule Gorgon.Learning.StatFit do
  @moduledoc """
  Fits the stat formula

      stat = clamp(floor, cap, base[breed][stat] + w+ * n+ - w- * n-)

  from observed horses, and estimates its out-of-sample error by leaving one
  horse out at a time.

  A dataset entry is `%{horse: name, breed: name, counts: %{stat => {n+, n-}},
  values: %{stat => integer | nil}}`. A value at the floor only says the raw
  value is at or below the floor; a value at the cap (e.g. "100+") only says it
  is at or above the cap. Both are fitted as bounds, not as exact values.

  Variants: `:split` (separate positive and negative weights), `:single` (one
  weight for both signs), and `:per_stat` / `:per_stat_single` (the same, but
  each stat has its own weights).
  """

  alias Gorgon.Engine.StatModel
  alias Gorgon.Learning.LeastSquares

  @doc """
  Fit one variant. Options: `:variant` (`:split`), `:caps` (`%{breed => %{stat => cap}}`
  with string keys, as stored), `:floor` (0), `:ceiling` (100).
  """
  def fit(dataset, opts \\ []) do
    variant = Keyword.get(opts, :variant, :split)
    floor = Keyword.get(opts, :floor, 0)
    ceiling = Keyword.get(opts, :ceiling, 100)
    caps = Keyword.get(opts, :caps, %{})

    obs = observations(dataset, caps, floor, ceiling)
    cells = obs |> Enum.map(&{&1.breed, &1.stat}) |> Enum.uniq() |> Enum.sort()
    cell_idx = cells |> Enum.with_index() |> Map.new()
    k = length(cells)

    stats = obs |> Enum.map(& &1.stat) |> Enum.uniq() |> Enum.sort()
    stat_idx = stats |> Enum.with_index() |> Map.new()
    m = length(stats)

    # Columns after the k bases hold the weights; `wcol` maps a stat to its
    # {positive, negative} weight columns (the same column twice when one
    # weight serves both signs).
    {n_params, wcol} =
      case variant do
        :split -> {k + 2, fn _ -> {k, k + 1} end}
        :single -> {k + 1, fn _ -> {k, k} end}
        :per_stat -> {k + 2 * m, fn st -> {k + 2 * stat_idx[st], k + 2 * stat_idx[st] + 1} end}
        :per_stat_single -> {k + m, fn st -> {k + stat_idx[st], k + stat_idx[st]} end}
      end

    rows =
      for o <- obs do
        {p, n} = o.counts
        {cp, cn} = wcol.(o.stat)

        x =
          %{cp => p * 1.0}
          |> Map.update(cn, -n * 1.0, &(&1 - n))
          |> Map.put(cell_idx[{o.breed, o.stat}], 1.0)

        {x, o.value * 1.0, o.kind}
      end

    %{beta: beta} = LeastSquares.fit(rows, n_params)

    weights =
      Map.new(stats, fn st ->
        {cp, cn} = wcol.(st)
        {st, {elem(beta, cp), elem(beta, cn)}}
      end)

    {w_pos, w_neg} = weights |> Map.values() |> hd()

    limits = limits(obs, weights)

    bases =
      Enum.reduce(cells, %{}, fn {b, s} = cell, acc ->
        base = Map.get(limits, cell, elem(beta, cell_idx[cell]))
        put_in(acc, [Access.key(b, %{}), Atom.to_string(s)], round2(base))
      end)

    params = %{
      "weights" =>
        if variant in [:per_stat, :per_stat_single] do
          %{
            "by_stat" =>
              Map.new(weights, fn {st, {wp, wn}} ->
                {Atom.to_string(st), %{"positive" => round3(wp), "negative" => round3(wn)}}
              end)
          }
        else
          %{"positive" => round3(w_pos), "negative" => round3(w_neg)}
        end,
      "floor" => floor,
      "ceiling" => ceiling,
      "bases" => bases,
      "caps" => caps,
      "bounded_bases" => bounded(obs)
    }

    model = StatModel.params(params)
    residuals = Enum.map(obs, &residual(model, &1))

    %{
      variant: variant,
      params: params,
      horses: length(dataset),
      values: length(obs),
      exact_values: Enum.count(obs, &(&1.kind == :exact)),
      error: rmse(for {r, :exact} <- residuals, do: r),
      bound_violations: Enum.count(residuals, fn {r, kind} -> kind != :exact and r != 0.0 end)
    }
  end

  @doc """
  Leave-one-horse-out check: refit without each horse and predict it. Returns
  the out-of-sample RMSE over exact values, per-stat bias and RMSE, and the
  values that could not be predicted (the horse was the only one of its breed
  with that stat).
  """
  def leave_one_out(dataset, opts \\ []) do
    caps = Keyword.get(opts, :caps, %{})
    floor = Keyword.get(opts, :floor, 0)
    ceiling = Keyword.get(opts, :ceiling, 100)

    per_horse =
      for entry <- dataset do
        train = Enum.reject(dataset, &(&1.horse == entry.horse))
        model = train |> fit(opts) |> Map.fetch!(:params) |> StatModel.params()

        for o <- observations([entry], caps, floor, ceiling) do
          case StatModel.value(model, o.breed, o.stat, o.counts) do
            nil ->
              %{horse: o.horse, stat: o.stat, kind: o.kind, residual: nil}

            _ ->
              %{horse: o.horse, stat: o.stat, kind: o.kind, residual: elem(residual(model, o), 0)}
          end
        end
      end
      |> List.flatten()

    exact = Enum.filter(per_horse, &(&1.kind == :exact and &1.residual))

    by_stat =
      exact
      |> Enum.group_by(& &1.stat)
      |> Map.new(fn {stat, rs} ->
        values = Enum.map(rs, & &1.residual)

        {stat,
         %{
           bias: round2(Enum.sum(values) / length(values)),
           error: rmse(values),
           n: length(values)
         }}
      end)

    %{
      error: rmse(Enum.map(exact, & &1.residual)),
      predicted: length(exact),
      unpredictable: Enum.count(per_horse, &is_nil(&1.residual)),
      bound_violations:
        Enum.count(per_horse, &(&1.kind != :exact and &1.residual not in [nil, 0.0])),
      by_stat: by_stat,
      residuals: per_horse
    }
  end

  @doc "RMSE of a model (`StatModel.params/2` form) on a dataset's exact values."
  def error(model, dataset, opts \\ []) do
    caps = Keyword.get(opts, :caps, %{})
    floor = Keyword.get(opts, :floor, 0)
    ceiling = Keyword.get(opts, :ceiling, 100)

    dataset
    |> observations(caps, floor, ceiling)
    |> Enum.filter(&(&1.kind == :exact))
    |> Enum.flat_map(fn o ->
      case StatModel.value(model, o.breed, o.stat, o.counts) do
        nil -> []
        _ -> [elem(residual(model, o), 0)]
      end
    end)
    |> rmse()
  end

  # One entry per (horse, stat) with a recorded value.
  defp observations(dataset, caps, floor, ceiling) do
    for e <- dataset, {stat, v} <- e.values, not is_nil(v) do
      cap = get_in(caps, [e.breed, Atom.to_string(stat)]) || ceiling

      kind =
        cond do
          v <= floor -> :at_most
          v >= cap -> :at_least
          true -> :exact
        end

      %{horse: e.horse, breed: e.breed, stat: stat, counts: e.counts[stat], value: v, kind: kind}
    end
  end

  # {actual - predicted, kind}; a bound that holds counts as 0.
  defp residual(model, o) do
    pred = StatModel.value(model, o.breed, o.stat, o.counts)

    r =
      case o.kind do
        :exact -> o.value - pred
        :at_most -> if pred <= o.value, do: 0.0, else: o.value - pred
        :at_least -> if pred >= o.value, do: 0.0, else: o.value - pred
      end

    {r * 1.0, o.kind}
  end

  # A base with no exact value is only known as a limit: the highest (or
  # lowest) base that keeps every reading at its bound, given the weights.
  defp limits(obs, weights) do
    obs
    |> Enum.group_by(&{&1.breed, &1.stat})
    |> Enum.filter(fn {_, os} -> Enum.all?(os, &(&1.kind != :exact)) end)
    |> Map.new(fn {cell, os} ->
      slack =
        for o <- os,
            {p, n} = o.counts,
            {w_pos, w_neg} = weights[o.stat],
            do: o.value - (w_pos * p - w_neg * n)

      if Enum.all?(os, &(&1.kind == :at_most)),
        do: {cell, Enum.min(slack)},
        else: {cell, Enum.max(slack)}
    end)
  end

  # Bases with no exact value: only a limit is known.
  defp bounded(obs) do
    obs
    |> Enum.group_by(&{&1.breed, &1.stat})
    |> Enum.filter(fn {_, os} -> Enum.all?(os, &(&1.kind != :exact)) end)
    |> Enum.map(fn {{b, s}, os} ->
      limit = if Enum.all?(os, &(&1.kind == :at_most)), do: "at_most", else: "at_least"
      %{"breed" => b, "stat" => Atom.to_string(s), "limit" => limit}
    end)
    |> Enum.sort_by(&{&1["breed"], &1["stat"]})
  end

  def rmse([]), do: nil
  def rmse(rs), do: round2(:math.sqrt(Enum.sum(Enum.map(rs, &(&1 * &1))) / length(rs)))

  defp round2(x), do: Float.round(x * 1.0, 2)
  defp round3(x), do: Float.round(x * 1.0, 3)
end

defmodule Gorgon.Learning.LeastSquares do
  @moduledoc """
  Small dense least squares for model fitting (tens of parameters, hundreds
  of rows), with one-sided (censored) observations.

  A row is `{x, y, kind}` where `x` is a sparse `%{param_index => coefficient}`,
  and `kind` is:

    * `:exact`    - the model should equal `y`
    * `:at_most`  - the true value is <= `y` (shown at the floor)
    * `:at_least` - the true value is >= `y` (shown at a cap, e.g. "100+")

  Censored rows only cost when the prediction is on the wrong side of their
  bound (squared hinge). This objective is convex; it is minimised by
  re-solving with the violated censored rows included until the set settles.
  A tiny ridge keeps parameters with no active rows (e.g. a base whose every
  value is at the floor) solvable; such a parameter ends at the bound, so it
  is reported as an upper or lower limit rather than an estimate.
  """

  @ridge 1.0e-6
  @max_rounds 100

  @doc "Fit `n_params` parameters. Returns `%{beta: tuple, rounds: n}`."
  def fit(rows, n_params) do
    exact = Enum.filter(rows, fn {_, _, kind} -> kind == :exact end)
    censored = Enum.reject(rows, fn {_, _, kind} -> kind == :exact end)
    iterate(exact, censored, n_params, MapSet.new(), 1)
  end

  defp iterate(exact, censored, n, active, round) do
    used = exact ++ for({r, i} <- Enum.with_index(censored), MapSet.member?(active, i), do: r)
    beta = solve(used, n)

    violated =
      for {{x, y, kind}, i} <- Enum.with_index(censored),
          violated?(predict(beta, x), y, kind),
          into: MapSet.new(),
          do: i

    # Keep rows that are active and still at (or past) their bound, add new
    # violations; stop when nothing changes.
    next =
      MapSet.union(
        violated,
        for(
          i <- active,
          {x, y, kind} = Enum.at(censored, i),
          violated?(predict(beta, x), y, kind, 1.0e-9),
          into: MapSet.new(),
          do: i
        )
      )

    cond do
      MapSet.equal?(next, active) or round >= @max_rounds -> %{beta: beta, rounds: round}
      true -> iterate(exact, censored, n, next, round + 1)
    end
  end

  defp violated?(pred, y, kind, tol \\ 0.0)
  defp violated?(pred, y, :at_most, tol), do: pred > y - tol
  defp violated?(pred, y, :at_least, tol), do: pred < y + tol

  @doc "Linear prediction for a sparse row."
  def predict(beta, x), do: Enum.reduce(x, 0.0, fn {j, c}, acc -> acc + c * elem(beta, j) end)

  # Normal equations (X'X + ridge I) b = X'y, solved by Gaussian elimination.
  defp solve(rows, n) do
    zero_a = Map.new(for i <- 0..(n - 1), j <- 0..(n - 1), do: {{i, j}, 0.0})
    zero_b = Map.new(for i <- 0..(n - 1), do: {i, 0.0})

    {a, b} =
      Enum.reduce(rows, {zero_a, zero_b}, fn {x, y, _}, {a, b} ->
        a =
          for {i, ci} <- x, {j, cj} <- x, reduce: a do
            a -> Map.update!(a, {i, j}, &(&1 + ci * cj))
          end

        b = Enum.reduce(x, b, fn {i, ci}, b -> Map.update!(b, i, &(&1 + ci * y)) end)
        {a, b}
      end)

    matrix =
      for i <- 0..(n - 1) do
        row = for j <- 0..(n - 1), do: a[{i, j}] + if(i == j, do: @ridge, else: 0.0)
        row ++ [b[i]]
      end

    matrix |> gauss() |> List.to_tuple()
  end

  defp gauss(m) do
    n = length(m)

    reduced =
      Enum.reduce(0..(n - 1), m, fn col, m ->
        {pivot_idx, _} =
          m
          |> Enum.with_index()
          |> Enum.drop(col)
          |> Enum.max_by(fn {row, _} -> abs(Enum.at(row, col)) end)
          |> then(fn {_, idx} -> {idx, nil} end)

        m = swap(m, col, pivot_idx)
        pivot_row = Enum.at(m, col)
        p = Enum.at(pivot_row, col)
        pivot_row = Enum.map(pivot_row, &(&1 / p))

        m
        |> List.replace_at(col, pivot_row)
        |> Enum.with_index()
        |> Enum.map(fn
          {row, ^col} ->
            row

          {row, _} ->
            f = Enum.at(row, col)
            if f == 0.0, do: row, else: Enum.zip_with(row, pivot_row, &(&1 - f * &2))
        end)
      end)

    Enum.map(reduced, &List.last/1)
  end

  defp swap(m, i, i), do: m

  defp swap(m, i, j) do
    a = Enum.at(m, i)
    b = Enum.at(m, j)
    m |> List.replace_at(i, b) |> List.replace_at(j, a)
  end
end

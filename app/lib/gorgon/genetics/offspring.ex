defmodule Gorgon.Genetics.Offspring do
  @moduledoc """
  Exact per-position foal distributions. Each parent passes one allele per
  position, 50/50, independently (verified). A parent is described per
  position by its chance of passing D: D = 1, x = 0.5, R = 0, and `?` uses a
  population prior.
  """

  @type probs :: {float(), float(), float()}

  @doc "Chance of passing D for a known state, or `prior` for `?`."
  def pass_d(?D, _prior), do: 1.0
  def pass_d(?x, _prior), do: 0.5
  def pass_d(?R, _prior), do: 0.0
  def pass_d(??, prior), do: prior

  @doc "`{P(D), P(x), P(R)}` for a foal of parents passing D with chances a, b."
  def cross(a, b), do: {a * b, a * (1 - b) + (1 - a) * b, (1 - a) * (1 - b)}

  @doc """
  Distribution for every position, as a tuple of `{pD, px, pR}`. `priors` is
  a tuple of pass-D chances per position (see `priors/2`), used only where a
  parent is unknown.
  """
  def distribution(sire, dam, priors \\ nil) when byte_size(sire) == byte_size(dam) do
    priors = priors || List.to_tuple(List.duplicate(0.5, byte_size(sire)))

    for {{s, d}, i} <-
          Enum.with_index(Enum.zip(:binary.bin_to_list(sire), :binary.bin_to_list(dam))) do
      prior = elem(priors, i)
      cross(pass_d(s, prior), pass_d(d, prior))
    end
    |> List.to_tuple()
  end

  @doc """
  Population pass-D chance per position from known states in `genomes`;
  0.5 where no genome knows the position.
  """
  def priors(genomes, total) do
    sums =
      Enum.reduce(genomes, List.duplicate({0.0, 0}, total), fn states, acc ->
        Enum.zip_with(acc, :binary.bin_to_list(states), fn
          acc_i, ?? -> acc_i
          {sum, n}, c -> {sum + pass_d(c, 0.5), n + 1}
        end)
      end)

    sums
    |> Enum.map(fn
      {_, 0} -> 0.5
      {sum, n} -> sum / n
    end)
    |> List.to_tuple()
  end

  def expected_mixed(dist),
    do: dist |> Tuple.to_list() |> Enum.reduce(0.0, fn {_, x, _}, acc -> acc + x end)

  def probability(dist, index, state) do
    {d, x, r} = elem(dist, index)

    case state do
      ?D -> d
      ?x -> x
      ?R -> r
    end
  end
end

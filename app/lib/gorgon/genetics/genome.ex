defmodule Gorgon.Genetics.Genome do
  @moduledoc """
  Functions over genome `states` strings: one byte per position,
  `D` (dominant), `R` (recessive), `x` (mixed) or `?` (unknown).
  """

  @states [?D, ?R, ?x, ??]

  def valid_states?(states) when is_binary(states),
    do: states |> :binary.bin_to_list() |> Enum.all?(&(&1 in @states))

  def unknown(total) when is_integer(total), do: :binary.copy("?", total)

  def unknown_count(states), do: count(states, ??)

  def complete?(states), do: unknown_count(states) == 0

  def count(states, char) when is_integer(char),
    do: for(<<c <- states>>, c == char, reduce: 0, do: (n -> n + 1))

  @doc "Global indices where both genomes are known and differ."
  def conflicts(a, b) when byte_size(a) == byte_size(b) do
    for {ca, cb, i} <- zip(a, b), ca != ??, cb != ??, ca != cb, do: i
  end

  def compatible?(a, b), do: conflicts(a, b) == []

  @doc "Fill unknown positions of `a` from `b`. Assumes `compatible?(a, b)`."
  def merge(a, b) when byte_size(a) == byte_size(b) do
    for {ca, cb, _} <- zip(a, b), into: "", do: <<if(ca == ??, do: cb, else: ca)>>
  end

  @doc "Overlay `{index, state}` pairs onto a states string."
  def put(states, pairs) do
    Enum.reduce(pairs, states, fn {i, <<s>>}, acc ->
      <<pre::binary-size(i), _, post::binary>> = acc
      <<pre::binary, s, post::binary>>
    end)
  end

  def at(states, index), do: binary_part(states, index, 1)

  defp zip(a, b),
    do: Enum.zip([:binary.bin_to_list(a), :binary.bin_to_list(b), 0..(byte_size(a) - 1)//1])
end

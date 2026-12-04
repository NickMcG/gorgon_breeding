defmodule Gorgon.Genetics.Layout do
  @moduledoc """
  Genome layout: chromosome lengths and coordinate conversion.

  Positions are addressed three ways:

    * global index, 0-based over the whole genome (what `states` strings use)
    * `{chromosome, position}`, both 1-based
    * coordinate strings like `"08B2"`: chromosome, group letter (4 positions
      per group, A = 1-4), index within the group
  """

  @enforce_keys [:lengths]
  defstruct [:lengths, :offsets, :total]

  @type t :: %__MODULE__{lengths: [pos_integer()], offsets: tuple(), total: pos_integer()}

  @groups ~c"ABCDEFGHIJKLMNOPQRSTUVWXYZ"
  @group_size 4

  def new(lengths) when is_list(lengths) do
    ends = Enum.scan(lengths, &(&1 + &2))
    offsets = [0 | Enum.drop(ends, -1)]
    %__MODULE__{lengths: lengths, offsets: List.to_tuple(offsets), total: Enum.sum(lengths)}
  end

  def chromosome_count(%__MODULE__{lengths: l}), do: length(l)

  def length_of(%__MODULE__{lengths: l}, chromosome), do: Enum.at(l, chromosome - 1)

  @doc "Global 0-based index of `{chromosome, position}` (both 1-based)."
  def index(%__MODULE__{} = layout, chromosome, position) do
    len = length_of(layout, chromosome)

    if is_nil(len) or chromosome < 1 or position < 1 or position > len do
      raise ArgumentError, "no position #{position} on chromosome #{chromosome}"
    end

    elem(layout.offsets, chromosome - 1) + position - 1
  end

  @doc "Inverse of `index/3`."
  def locate(%__MODULE__{} = layout, index) when index >= 0 and index < layout.total do
    chromosome =
      Enum.find(1..chromosome_count(layout), fn c ->
        index < elem(layout.offsets, c - 1) + length_of(layout, c)
      end)

    {chromosome, index - elem(layout.offsets, chromosome - 1) + 1}
  end

  @doc ~S|`{8, 6}` -> `"08B2"`.|
  def coord(chromosome, position) do
    group = Enum.at(@groups, div(position - 1, @group_size))
    pad(chromosome) <> <<group>> <> Integer.to_string(rem(position - 1, @group_size) + 1)
  end

  def coord_of_index(%__MODULE__{} = layout, index) do
    {c, p} = locate(layout, index)
    coord(c, p)
  end

  @doc ~S|`"08B2"` or `"8B2"` -> `{8, 6}`.|
  def parse_coord(string) do
    case Regex.run(~r/^(\d{1,2})([A-Z])([1-4])$/, string) do
      [_, c, <<g>>, i] ->
        {:ok, {String.to_integer(c), (g - ?A) * @group_size + String.to_integer(i)}}

      _ ->
        {:error, {:bad_coord, string}}
    end
  end

  def index_of_coord(%__MODULE__{} = layout, string) do
    with {:ok, {c, p}} <- parse_coord(string), do: {:ok, index(layout, c, p)}
  end

  @doc "Global indices of positions `from..to` (1-based) on a chromosome."
  def range(%__MODULE__{} = layout, chromosome, from \\ 1, to \\ nil) do
    to = to || length_of(layout, chromosome)
    Enum.map(from..to//1, &index(layout, chromosome, &1))
  end

  @doc "The slice of a states string for one chromosome."
  def chromosome_states(%__MODULE__{} = layout, states, chromosome) do
    binary_part(states, elem(layout.offsets, chromosome - 1), length_of(layout, chromosome))
  end

  defp pad(n) when n < 10, do: "0" <> Integer.to_string(n)
  defp pad(n), do: Integer.to_string(n)
end

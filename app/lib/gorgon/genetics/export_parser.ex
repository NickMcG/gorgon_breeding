defmodule Gorgon.Genetics.ExportParser do
  @moduledoc """
  Parses the game's genome export (format v1.0):

      [Overview]
      Format=v1.0
      Character=...
      Entity=Baby Horse 197
      Genome=Horse

      [Genes]
      01=       DDRR RRRR ...

  Species-generic: the layout to validate against comes from the profile.
  """

  alias Gorgon.Genetics.{Genome, Layout}

  @type parsed :: %{
          overview: %{String.t() => String.t()},
          chromosomes: %{pos_integer() => String.t()}
        }

  @spec parse(String.t()) :: {:ok, parsed} | {:error, term()}
  def parse(text) when is_binary(text) do
    sections = sections(text)

    with {:ok, overview_lines} <- fetch_section(sections, "Overview"),
         {:ok, gene_lines} <- fetch_section(sections, "Genes"),
         {:ok, chromosomes} <- parse_genes(gene_lines) do
      {:ok, %{overview: parse_pairs(overview_lines), chromosomes: chromosomes}}
    end
  end

  @doc "Checks chromosome count and lengths, and returns one states string."
  @spec to_states(parsed, Layout.t()) :: {:ok, String.t()} | {:error, term()}
  def to_states(%{chromosomes: chromosomes}, %Layout{} = layout) do
    expected = Layout.chromosome_count(layout)

    cond do
      map_size(chromosomes) != expected or
          Map.keys(chromosomes) |> Enum.sort() != Enum.to_list(1..expected) ->
        {:error, {:chromosome_count, map_size(chromosomes), expected}}

      bad = Enum.find(1..expected, &(byte_size(chromosomes[&1]) != Layout.length_of(layout, &1))) ->
        {:error,
         {:chromosome_length, bad, byte_size(chromosomes[bad]), Layout.length_of(layout, bad)}}

      true ->
        {:ok, Enum.map_join(1..expected, &chromosomes[&1])}
    end
  end

  defp sections(text) do
    text
    |> String.split(~r/\R/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.chunk_while(
      nil,
      fn line, acc ->
        case Regex.run(~r/^\[(.+)\]$/, line) do
          [_, name] -> if acc, do: {:cont, finish(acc), {name, []}}, else: {:cont, {name, []}}
          nil when acc == nil -> {:cont, acc}
          nil -> {:cont, put_elem(acc, 1, [line | elem(acc, 1)])}
        end
      end,
      fn
        nil -> {:cont, nil}
        acc -> {:cont, finish(acc), nil}
      end
    )
    |> Map.new()
  end

  defp finish({name, lines}), do: {name, Enum.reverse(lines)}

  defp fetch_section(sections, name) do
    case Map.fetch(sections, name) do
      {:ok, lines} -> {:ok, lines}
      :error -> {:error, {:missing_section, name}}
    end
  end

  defp parse_pairs(lines) do
    for line <- lines, [k, v] <- [String.split(line, "=", parts: 2)], into: %{} do
      {String.trim(k), String.trim(v)}
    end
  end

  defp parse_genes(lines) do
    Enum.reduce_while(lines, {:ok, %{}}, fn line, {:ok, acc} ->
      with [num, groups] <- String.split(line, "=", parts: 2),
           {n, ""} <- Integer.parse(String.trim(num)),
           states = String.replace(groups, ~r/\s+/, ""),
           true <- Genome.valid_states?(states),
           false <- Map.has_key?(acc, n) do
        {:cont, {:ok, Map.put(acc, n, states)}}
      else
        _ -> {:halt, {:error, {:bad_gene_line, line}}}
      end
    end)
  end
end

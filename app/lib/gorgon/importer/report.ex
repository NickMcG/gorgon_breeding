defmodule Gorgon.Importer.Report do
  @moduledoc "Counts and messages collected during an import."

  defstruct counts: %{}, messages: [], data: %{}

  def new, do: %__MODULE__{}

  def count(%__MODULE__{} = r, key, n \\ 1),
    do: %{r | counts: Map.update(r.counts, key, n, &(&1 + n))}

  def info(r, msg), do: add(r, :info, msg)
  def warn(r, msg), do: add(r, :warn, msg)
  def error(r, msg), do: add(r, :error, msg)

  def put_data(r, key, value), do: %{r | data: Map.put(r.data, key, value)}

  def merge(%__MODULE__{} = a, %__MODULE__{} = b) do
    %__MODULE__{
      counts: Map.merge(a.counts, b.counts, fn _, x, y -> x + y end),
      messages: b.messages ++ a.messages,
      data: Map.merge(a.data, b.data)
    }
  end

  def messages(%__MODULE__{messages: m}, level \\ nil),
    do: m |> Enum.reverse() |> Enum.filter(fn {l, _} -> is_nil(level) or l == level end)

  defp add(r, level, msg), do: %{r | messages: [{level, msg} | r.messages]}
end

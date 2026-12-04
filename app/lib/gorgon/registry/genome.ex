defmodule Gorgon.Registry.Genome do
  @moduledoc "An immutable genome snapshot (one export or one tracking-CSV row)."
  use Ecto.Schema
  import Ecto.Changeset

  @sources ~w(export selector_csv horn_csv)

  schema "genomes" do
    belongs_to :horse, Gorgon.Registry.Horse
    field :species, :string
    field :states, :string
    field :unknown_count, :integer
    field :source, :string
    field :source_path, :string
    field :raw_text, :string
    field :content_hash, :string
    field :character, :string
    field :format, :string
    field :captured_at, :utc_datetime
    timestamps(type: :utc_datetime, updated_at: false)
  end

  def changeset(genome, attrs) do
    genome
    |> cast(attrs, [
      :horse_id,
      :species,
      :states,
      :unknown_count,
      :source,
      :source_path,
      :raw_text,
      :content_hash,
      :character,
      :format,
      :captured_at
    ])
    |> validate_required([
      :horse_id,
      :species,
      :states,
      :unknown_count,
      :source,
      :raw_text,
      :content_hash
    ])
    |> validate_inclusion(:source, @sources)
    |> unique_constraint([:horse_id, :content_hash])
  end

  def hash(text), do: :crypto.hash(:sha256, text) |> Base.encode16(case: :lower)
end

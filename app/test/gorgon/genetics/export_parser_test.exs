defmodule Gorgon.Genetics.ExportParserTest do
  use ExUnit.Case, async: true

  alias Gorgon.Fixtures
  alias Gorgon.Genetics.{ExportParser, Genome, Layout}
  alias Gorgon.Species.Horse

  test "every fixture export parses to a complete 1,576-position genome" do
    files = Path.wildcard(Path.join(Fixtures.exports_dir(), "Genes_*.txt"))
    assert length(files) == 19

    for file <- files do
      {:ok, parsed} = file |> File.read!() |> ExportParser.parse()
      assert parsed.overview["Format"] == "v1.0"
      assert parsed.overview["Genome"] == "Horse"
      {:ok, states} = ExportParser.to_states(parsed, Horse.layout())
      assert byte_size(states) == 1576
      assert Genome.complete?(states), "#{file} has unknown positions"
    end
  end

  test "reads the overview and a final 2-state group" do
    text = File.read!(Path.join(Fixtures.exports_dir(), "Genes_BabyHorse197.txt"))
    {:ok, parsed} = ExportParser.parse(text)
    assert parsed.overview["Entity"] == "Baby Horse 197"
    assert byte_size(parsed.chromosomes[11]) == 42

    assert Layout.chromosome_states(
             Horse.layout(),
             elem(ExportParser.to_states(parsed, Horse.layout()), 1),
             1
           ) == "DDRRRRRRRRRRRRDRDRRRRRRR"
  end

  test "CRLF line endings parse the same" do
    text = File.read!(Path.join(Fixtures.exports_dir(), "Genes_BabyHorse197.txt"))
    assert ExportParser.parse(String.replace(text, "\n", "\r\n")) == ExportParser.parse(text)
  end

  test "rejects malformed exports" do
    assert {:error, {:missing_section, "Genes"}} = ExportParser.parse("[Overview]\nEntity=A\n")
    assert {:error, {:bad_gene_line, _}} = ExportParser.parse("[Overview]\n[Genes]\n01=DDZD\n")

    {:ok, short} = ExportParser.parse("[Overview]\nEntity=A\n[Genes]\n01=DDDD\n")
    assert {:error, {:chromosome_count, 1, 48}} = ExportParser.to_states(short, Horse.layout())

    text = File.read!(Path.join(Fixtures.exports_dir(), "Genes_BabyHorse197.txt"))
    {:ok, parsed} = ExportParser.parse(String.replace(text, "01=       DDRR", "01=       DDR"))

    assert {:error, {:chromosome_length, 1, 23, 24}} =
             ExportParser.to_states(parsed, Horse.layout())
  end
end

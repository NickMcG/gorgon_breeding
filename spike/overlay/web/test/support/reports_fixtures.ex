defmodule OverlaySpike.ReportsFixtures do
  @moduledoc false

  def genome(entity) do
    "[Overview]\nFormat=v1.0\nCharacter=Tester\nEntity=#{entity}\nGenome=Horse\n\n[Genes]\n01=DRxD ?D\n"
  end

  @doc "Writes `{name, contents, mtime_posix}` files into `dir`."
  def write_files(dir, files) do
    File.mkdir_p!(dir)

    for {name, contents, mtime} <- files do
      path = Path.join(dir, name)
      File.write!(path, contents)
      File.touch!(path, mtime)
    end

    dir
  end
end

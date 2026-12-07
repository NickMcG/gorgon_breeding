defmodule Gorgon.Native.PreviewScan do
  @moduledoc """
  Calls the Swift helper `priv/native/preview_scan.swift` (macOS frameworks
  only: ImageIO, CoreGraphics, Vision). It is compiled with `swiftc` on first
  use, and again whenever the source is newer than the binary.
  """

  @source "native/preview_scan.swift"

  def source, do: Path.join(:code.priv_dir(:gorgon), @source)

  def binary do
    dir =
      Application.get_env(:gorgon, :native_build_dir) ||
        Path.join(System.tmp_dir!(), "gorgon_native")

    Path.join(dir, "preview_scan")
  end

  @doc "Compile the helper if missing or out of date."
  def ensure_built do
    bin = binary()

    if stale?(bin) do
      File.mkdir_p!(Path.dirname(bin))

      case System.cmd("swiftc", ["-O", source(), "-o", bin], stderr_to_stdout: true) do
        {_, 0} -> :ok
        {out, _} -> {:error, {:swiftc, out}}
      end
    else
      :ok
    end
  end

  defp stale?(bin) do
    case {File.stat(bin, time: :posix), File.stat(source(), time: :posix)} do
      {{:ok, b}, {:ok, s}} -> b.mtime < s.mtime
      _ -> true
    end
  end

  @doc """
  Analyze a screenshot; writes the crop (JPEG, half size unless `full: true`)
  and silhouette mask (PNG). Returns the decoded JSON (string keys).
  """
  def analyze(png, crop_path, mask_path, opts \\ []) do
    args = ["analyze", png, crop_path, mask_path] ++ if(opts[:full], do: ["full"], else: [])

    with :ok <- ensure_built(),
         {out, 0} <- System.cmd(binary(), args, stderr_to_stdout: true) do
      {:ok, Jason.decode!(out)}
    else
      {out, _code} when is_binary(out) -> {:error, String.trim(out)}
      {:error, _} = e -> e
    end
  end

  @doc """
  Reads text in each box `{x, y, w, h}` (enlarged 4x first). Returns one
  list of strings per box, left to right.
  """
  def ocr(_png, []), do: {:ok, []}

  def ocr(png, boxes) do
    specs = Enum.map(boxes, fn {x, y, w, h} -> Enum.map_join([x, y, w, h], ",", &round/1) end)

    with :ok <- ensure_built(),
         {out, 0} <- System.cmd(binary(), ["ocr", png | specs], stderr_to_stdout: true) do
      {:ok, Jason.decode!(out)}
    else
      {out, _code} when is_binary(out) -> {:error, String.trim(out)}
      {:error, _} = e -> e
    end
  end

  @doc "Move a file to the user's Trash (recoverable)."
  def trash(path) do
    with :ok <- ensure_built(),
         {_, 0} <- System.cmd(binary(), ["trash", path], stderr_to_stdout: true) do
      :ok
    else
      {out, _} when is_binary(out) -> {:error, String.trim(out)}
      {:error, _} = e -> e
    end
  end
end

defmodule GorgonWeb.HorseImageController do
  @moduledoc "Serves saved horse crops from config `:horse_images_dir` (read-only, no paths outside it)."
  use GorgonWeb, :controller

  def show(conn, %{"path" => parts}) do
    root = Application.get_env(:gorgon, :horse_images_dir)
    rel = Path.join(parts)

    with true <- is_binary(root),
         {:ok, safe} <- Path.safe_relative(rel),
         path = Path.join(root, safe),
         true <- Path.extname(path) in [".jpg", ".png"] and File.regular?(path) do
      conn
      |> put_resp_content_type(MIME.from_path(path))
      |> send_file(200, path)
    else
      _ -> send_resp(conn, 404, "not found")
    end
  end
end

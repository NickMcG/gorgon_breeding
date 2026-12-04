defmodule Gorgon.Repo do
  use Ecto.Repo,
    otp_app: :gorgon,
    adapter: Ecto.Adapters.SQLite3
end

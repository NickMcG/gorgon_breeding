# `:local` tests read files on Nick's Mac (run with `mix test --include local`).
ExUnit.start(exclude: [:local])
Ecto.Adapters.SQL.Sandbox.mode(Gorgon.Repo, :manual)

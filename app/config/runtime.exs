import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/gorgon start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :gorgon, GorgonWeb.Endpoint, server: true
end

config :gorgon, GorgonWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :gorgon, GorgonWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/gorgon_web/router\.ex$"E,
        ~r"lib/gorgon_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  # The packaged overlay app (Phase 6d): a release started by the Tauri shell
  # on this Mac only. It shares the database the mix tasks use (dev), so the
  # app and `mix gorgon.*` always see the same data; the CSVs in docs/data stay
  # the source of truth (paths are fixed at build time in config.exs).
  support = Path.expand("~/Library/Application Support/GorgonBreeding")
  File.mkdir_p!(support)

  config :gorgon, Gorgon.Repo,
    database: System.get_env("DATABASE_PATH") || Path.join(support, "gorgon_dev.db"),
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  # Signs cookies; generated once and kept beside the database.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      (
        path = Path.join(support, "secret_key_base")

        case File.read(path) do
          {:ok, key} when byte_size(key) >= 64 ->
            String.trim(key)

          _ ->
            key = :crypto.strong_rand_bytes(48) |> Base.encode64()
            File.write!(path, key)
            File.chmod!(path, 0o600)
            key
        end
      )

  config :gorgon, GorgonWeb.Endpoint,
    url: [
      host: "localhost",
      port: String.to_integer(System.get_env("PORT", "4000")),
      scheme: "http"
    ],
    # Local only: the overlay window and a browser on this Mac.
    http: [ip: {127, 0, 0, 1}],
    check_origin: ["//localhost", "//127.0.0.1"],
    secret_key_base: secret_key_base
end

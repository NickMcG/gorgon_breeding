import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :gorgon, Gorgon.Repo,
  database: Path.join(System.tmp_dir!(), "gorgon_test#{System.get_env("MIX_TEST_PARTITION")}.db"),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :gorgon, GorgonWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "DLw3/ugm8BoxvUHulLy5YVNclLlIAzcgey56XkyUbCvg42Q0RoP64zepuSaKaF4Q",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Tests never touch the real game folder or the repo archive.
config :gorgon,
  reports_dir: "/nonexistent/reports",
  wild_archive_dir: "/nonexistent/archive",
  screenshots_dir: "/nonexistent/screenshots",
  horse_images_dir: "/nonexistent/horse_images",
  fit_archive_dir: nil,
  data_dir: "/nonexistent/data",
  overlay_plan_cache: false,
  overlay_watcher: false,
  trash_screenshots: false

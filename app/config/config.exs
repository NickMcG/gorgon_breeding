# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :gorgon,
  reports_dir:
    Path.expand("~/Library/Application Support/unity.Elder Game.Project Gorgon/Reports"),
  wild_archive_dir: Path.expand("../../archive/wild_horses", __DIR__),
  screenshots_dir:
    Path.expand("~/Library/Application Support/unity.Elder Game.Project Gorgon/Screenshots"),
  horse_images_dir: Path.expand("../../docs/data/horse_images", __DIR__),
  native_build_dir: Path.expand("../_build/native", __DIR__),
  # A shot of this horse each session sets the size scale; 167 px wide in the
  # 751x462 preview panel at the original camera angle (2026-12-04).
  preview_reference: {"Baby Horse 197", 167},
  trash_screenshots: true,
  # Stable slots in game, and how many hold animals that are not part of the
  # breeding program (2 combat pets, 1 non-breedable mount; Nick, 2026-12-07).
  stable_slots: 24,
  reserved_slots: 3,
  # Breeding timing in minutes, unmodified game values (Nick, 2026-12-07):
  # mating 3 h 24 min, gestation 3 days, recovery 2 h 38 min (stallion after
  # any attempt; mare after a failed attempt or foaling).
  mating_minutes: 204,
  gestation_minutes: 3 * 24 * 60,
  recovery_minutes: 158,
  # Hypothesis (one reading, 2026-12-11): a stallion recovers longer after a
  # successful mating. 227 x 221 (started ~06:01, pregnant) showed 227 ready at
  # ~14:07 = 4 h 42 min after the mating ended; 197 after a failed attempt
  # recovered in the base 2 h 38 min.
  sire_success_recovery_minutes: 282,
  # Every model fit is also kept here as JSON (in git), so the database can
  # be rebuilt from files (Gorgon.Learning.FitArchive).
  fit_archive_dir: Path.expand("../../docs/data/model_fits", __DIR__),
  # Tracking CSVs (source of truth) the overlay writes: matings.csv, horse_stats.csv.
  data_dir: Path.expand("../../docs/data", __DIR__),
  # Simulated foals per pair for the overlay's background look-ahead (~90 s at 400).
  overlay_foals: 400,
  # Headgear hypotheses (unverified, see CLAUDE.md): positions whose
  # recessive allele may give horns; `mix gorgon.stable` lists carriers.
  headgear_candidates: ["08B2", "12H4", "12I1", "12I2", "12J3"],
  # Mares bred per round when judging what a horse is worth to the stable.
  stable_mares_per_round: 4,
  # Gene hunting: a wild horse that raises the round value by at least this
  # much is a "capture" (Nick, 2026-12-09; bred horses judged as new gain
  # 67-217, wild ones 0).
  hunt_capture_gain: 5.0,
  # Game cap on mating attempts plus pregnancies open at once (Nick,
  # 2026-12-10: 5 now, 6 after 9 more Animal Husbandry levels).
  max_open_matings: 5,
  # Horses never suggested for release (Nick, 2026-12-03: keep 207, mares
  # are scarce).
  keep_horses: ["Baby Horse 207"],
  # Mating success base by first date it applied (see Gorgon.Engine.Mating):
  # 42 on 2026-12-04, 52 on 2026-12-09 (+10; husbandry skill +1 of it at most),
  # 42 again on 2026-12-11 (moon age ~2.3 days; 12-09/12-10 readings at ~0.3-0.9).
  mating_success_base: [{"2026-12-04", 42}, {"2026-12-09", 52}, {"2026-12-11", 42}],
  ecto_repos: [Gorgon.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :gorgon, GorgonWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: GorgonWeb.ErrorHTML, json: GorgonWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Gorgon.PubSub,
  live_view: [signing_salt: "ItmA91ND"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  gorgon: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  gorgon: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

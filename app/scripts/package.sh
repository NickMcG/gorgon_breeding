#!/usr/bin/env bash
# Builds "Gorgon Breeding.app" (Phase 6d): a prod release of this app, bundled
# into the Tauri shell, which starts it on launch and stops it on quit.
#
#   app/scripts/package.sh
#
# Result: app/src-tauri/target/release/bundle/macos/Gorgon Breeding.app
# (drag it to /Applications if you like). Data stays where it is: docs/data
# in this repo (paths fixed at build time, so rebuild after moving the repo)
# and the database in ~/Library/Application Support/GorgonBreeding.
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$app_dir"

export MIX_ENV=prod

echo "== deps and assets"
mix deps.get
# Compile first: Phoenix generates the colocated CSS/JS that tailwind reads.
mix compile
mix assets.deploy

echo "== release -> src-tauri/server"
mix release gorgon --overwrite --path src-tauri/server

# assets.deploy left digested copies in priv/static; dev does not use them.
mix phx.digest.clean --all

echo "== Tauri app"
cd src-tauri
# tauri.bundle.json adds the release as a bundle resource (kept out of
# tauri.conf.json so `cargo tauri dev` builds without it).
cargo tauri build --config tauri.bundle.json

echo
echo "Built: $app_dir/src-tauri/target/release/bundle/macos/Gorgon Breeding.app"

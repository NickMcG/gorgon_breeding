# Phase 0: overlay spike (throwaway)

Goal: prove a Tauri window can sit always-on-top at the right edge of the
screen, load a local Phoenix LiveView page, toggle with a global hotkey, and
read the game's Reports folder, all while Project: Gorgon runs windowed.

Nothing here is kept for the real app except what we learn.

## Layout

```
spike/overlay/
  web/          Phoenix app (OverlaySpike), served on http://localhost:4000
  src-tauri/    Tauri v2 shell that loads http://localhost:4000
```

## 1. Toolchain (once per machine)

```sh
xcode-select --install                 # skip if already installed
curl --proto '=https' --tlsv1.2 https://sh.rustup.rs -sSf | sh
source "$HOME/.cargo/env"
cargo install tauri-cli --version '^2.0.0' --locked

asdf --version                         # 0.16+ uses `asdf set`, older uses `asdf local`
brew install autoconf openssl@3
export KERL_CONFIGURE_OPTIONS="--without-javac --without-wx"
asdf plugin add erlang  2>/dev/null; asdf plugin add elixir 2>/dev/null
asdf latest erlang; asdf latest elixir # pick versions, then install them
```

## 2. Generate the two projects (from this folder)

```sh
cd spike/overlay
mix archive.install hex phx_new
mix phx.new web --app overlay_spike --module OverlaySpike \
  --no-ecto --no-mailer --no-dashboard --no-gettext --install

cargo tauri init --ci --app-name overlay-spike --window-title "Breeding" \
  --frontend-dist ../dist --dev-url http://localhost:4000 \
  --before-dev-command "" --before-build-command ""
mkdir -p dist && echo '<!doctype html><p>build placeholder</p>' > dist/index.html
cd src-tauri && cargo tauri add global-shortcut && cd ..
```

Done on top of the generated projects:

- `src-tauri/tauri.conf.json`: window `main`, always on top, on all Spaces,
  no Dock/taskbar entry, starts hidden.
- `src-tauri/src/lib.rs`: docks the window to the right edge of the current
  monitor's work area (400 pt wide, full height minus menu bar/Dock), and
  registers Ctrl+Option+B to hide/show (re-docks on show).
- `web/lib/overlay_spike/reports.ex`: read-only listing of the Reports folder,
  newest first, plus the newest genome's `Entity`.
- `web/lib/overlay_spike_web/live/reports_live.ex`: LiveView at `/`, polls
  the folder every 2 s (a real watcher is Phase 6).

## 3. Run

```sh
cd spike/overlay/web && mix phx.server        # terminal 1
cd spike/overlay && cargo tauri dev           # terminal 2
```

## Checklist (Nick, with the game running windowed): all passed 2026-12-02

- [x] Window opens docked to the right edge, about 400 px wide, full height
- [x] It stays on top while clicking and moving in the game
- [x] Typing into the overlay works; clicking back into the game returns focus
- [x] The hotkey (Ctrl+Option+B) hides and shows the window (no Accessibility/Input Monitoring prompt)
- [x] The page lists the files in the Reports folder and shows the newest genome's Entity name
- [x] LiveView updates when a new export is saved (stretch)

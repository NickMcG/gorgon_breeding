# Phase 6: Overlay UI — Design (draft for review)

Status: reviewed by Nick 2026-12-08 (answers at the end). Nothing built yet.

## Goal

Run the breeding program beside the game instead of from the terminal. The
overlay should cover everything Nick does during a play session:

1. A foal is born: export its genes, take a preview screenshot, check what was read, keep it.
2. Choose the next mating: who is free, which pair is best, how long until a horse is free.
3. Record a mating: started, pregnant, failed, born; or chances checked without mating.
4. Stable decisions: who to release when slots run out.
5. Later: gene hunting (judge a wild horse from its export before capture).

The mix commands stay; the UI calls the same engine functions.

## What the spike already proved (Phase 0, 2026-12-02)

A Tauri v2 window docked to the right edge (400 pt wide, full height),
always on top, on all Spaces, toggled by Ctrl+Option+B, loading a Phoenix
LiveView page on localhost, with typing and focus working beside the
windowed game. Phase 6 reuses that shell code (`spike/overlay/src-tauri`).

## Architecture

```
 Game ──writes──> Reports/Genes_*.txt      Screenshots/Gorgon-*.png
                         │                          │
                         ▼                          ▼
                 Gorgon.Watcher (FSEvents, debounced, one GenServer)
                         │ runs the existing importers
                         ▼
   docs/data/*.csv  <──writes── Engine + Registry (SQLite) ──PubSub──> LiveViews
   (source of truth)              ▲                                       │
                                  └──────── buttons / forms ──────────────┘
                                                              Tauri window (or browser)
```

- **One app.** The UI lives in the existing `app/` (Phoenix is already set
  up there). The Tauri shell moves from the spike to `app/src-tauri/`.
- **Watcher.** `file_system` (macOS FSEvents) watches the Reports and
  Screenshots folders. A file counts as new once its size stops changing for
  1 s. Genes files run the genome import; screenshots run the screenshot
  scan. Results go to an **inbox** (below) and every page refreshes through
  PubSub. The folder rules stay exactly as today: Reports is read-only except
  archiving `Genes_WildHorse.txt`; only unflagged imported previews go to the
  macOS Trash.
- **Source of truth (choose).** Recommended: the CSVs in `docs/data` stay the
  source of truth, as now. The UI writes them through small writers like
  `MatingLog` (one line changed, line endings kept) and re-imports. They stay
  readable, editable in a spreadsheet, and versioned in git; the SQLite
  database can be rebuilt from them at any time. Alternative: the database
  becomes the source and CSVs become exports (simpler writes, but hand edits
  and git history are lost).
- **Slow computations.** The fast estimate (stable, one-generation plan) is
  instant. The look-ahead with 400 foals takes about 90 s, so it runs in the
  background after anything changes; the page shows the last result with its
  time and a "recomputing" marker.

## Timers (new)

The game times are known (mating 3 h 24 min, gestation 3 days, recovery
2 h 38 min), so the app can show countdowns if it knows when each mating
started. matings.csv records only a date today.

Proposal: add a `started_at` column (local date and time). The "Mating
started" button fills it with the current time; for older rows it stays
blank and no countdown is shown. From it the app derives:

- mating ends (both horses busy until then)
- stallion ready (end + 2 h 38 min)
- foal due (end + 3 days), mare ready after foaling (+ 2 h 38 min)
- mare ready after a failed attempt (end + 2 h 38 min)

Gestation modifiers: a field to override a row's due time if the game shows
a different one.

## Pages

The window is about 400 pt wide, so pages use stacked cards, not wide
tables. The same pages open in a normal browser at `localhost:4000` for a
larger view.

**Now** (home): what needs attention.

```
┌ Now ─────────────────────────────┐
│ Slots  1 free (17 horses, 3 busy)│
│ ── In progress ──                │
│ 197 × 02B1  mating   ends 1h 52m │
│ 226 × 221   mating   result?  [✓][✗]
│ 197 × 220   pregnant due 2d 21h  │
│ ── Free soon ──                  │
│ 197 ready in 4h 30m              │
│ ── Next suggested ──             │
│ 197 × 207  gain 10  next 196     │
│            [Start mating]        │
│ ── Inbox (2) ──                  │
│ Baby Horse 229 genes imported    │
│ Screenshot 229: check stats  >   │
└──────────────────────────────────┘
```

**Inbox / new horse**: each new export or screenshot as a card. A screenshot
shows the crop, what was read (name, breed, sex from the Virility/Fertility
label, parents, seven stats) and its flags, in an editable form with coat,
markings, mane, effects, horns. **Keep** writes the horse_stats.csv row and,
for a foal, marks its mating `foal`. The model's prediction from the genome
is shown beside each stat, so a misread stands out.

**Plan**: the suggested round (one mating per available mare, best first,
limited by free slots), each with gain, next-foal value, breed chance and
the game's success and male chances, and a **Start mating** button.
Expandable: every sire for a chosen mare.

**Stable**: one card per horse (verdict, score, best mating, loss, unique
alleles, headgear candidates), sorted keep / check alleles / candidate.
**Release** asks for confirmation, warns about unique alleles and missing
visuals, then marks the horse released in horse_stats.csv (the record stays).

**Horse**: stats with prediction, parents and foals, wanted positions shown /
fixed, unique alleles, saved images.

**Collapsed strip (choose)**: a narrow bar instead of hiding fully.
Recommended content: free slots, the next timer, and the inbox count.

## Build order

Each step is usable on its own (in a browser before the shell exists).

- **6a. Pages + writers (browser).** Now, Plan, Stable, Horse; mating buttons;
  `started_at` and timers; horse_stats.csv writer. Run with `mix phx.server`.
- **6b. Watcher + inbox.** Automatic imports, screenshot review form.
- **6c. Tauri shell.** Move the spike shell into `app/src-tauri`, docked and
  hotkeyed as tested; collapsed strip.
- **6d. Packaging.** A `mix release` as a Tauri sidecar inside one `.app`
  that starts the server with the window. Data stays where it is (Dropbox
  `docs/data`, database in Application Support).
- **6e. Gene hunting** (deferred from Phase 4): a `Genes_WildHorse.txt`
  export gets a card: wanted alleles no active horse carries, alleles held
  by one horse or one sex, headgear candidates, and the best expected foal
  with a stable partner. Then it is archived as today.

## Nick's answers (2026-12-08)

1. Source of truth: the CSVs stay; the SQLite database (in use since Phase 1)
   is rebuilt from them. Gap to close in 6a: model fits and saved predictions
   exist only in the database, so each saved fit is also written to
   `docs/data/model_fits/` (JSON) and re-loaded on import.
2. `started_at` in matings.csv: yes.
3. Screenshot imports: confirm each with **Keep** for now.
4. Collapsed strip: yes, with free slots, the next timer and the inbox count;
   revisit after use.
5. Branches: stay stacked for now (`phase6/overlay` from `phase4/solver`); Nick
   will open PRs to review later.

## 6b as built (2026-12-09)

- `Gorgon.Overlay.Watcher` (started with the web server only; off in tests).
  `file_system` on Reports and Screenshots; a file is handled once its size is
  unchanged for 1 s. A `Genes_*.txt` is imported on its own (then the
  parentage check and saved-prediction check); `Genes_WildHorse.txt` is
  archived after import. Screenshots are imported as a batch (so a 197 shot in
  the same batch sets the scale) in review mode. At start: a catch-up of both
  folders. Import warnings and errors are kept (last 30) for the inbox page.
- Review mode (`Screenshots.import_dir(review: true)`): crops, the screenshots
  table and `screenshots.csv` are written as before, but nothing is moved to
  the Trash and no stats are filled in. The shot is `review: "pending"`.
- `Gorgon.Overlay.Inbox`: `draft` (a non-blank horse_stats.csv value wins;
  otherwise the screen; sex from the Virility/Fertility label; parents matched
  to registry names; height wording only from a clean standard preview with a
  session reference), `keep` (validates sex, stats 0-100 and parents; writes
  only columns the file has; a new row also marks its parents' open
  pending/pregnant mating `foal`; trashes only an unflagged shot), `dismiss`.
- `/inbox` lists pending shots, horses with genes but no stats, and the import
  log; `/inbox/:id` is the review form (stat input · screen · model, a stat
  more than 12 from the model highlighted). The Now page shows the inbox count.
- Not done yet: extra views from the watcher are not detected as such (a
  rotated-camera shot is flagged `not_head_on` and so never trashed; Keep still
  records its looks). `mix gorgon.screenshots --view` remains for that.

## 6c as built (2026-12-09)

- `app/src-tauri` (copied from `spike/overlay/src-tauri`; the spike stays as
  the Phase 0 record). Product "Gorgon Breeding", identifier
  `local.gorgon.breeding`, bundle target `app` only.
- Modes: expanded (as the spike: docked right, 400 pt, full height, title
  bar, min width 320) and strip (72 x 240 pt, undecorated, not resizable,
  on the right edge of the work area, top edge a quarter of the way down (Nick, 2026-12-09; was centred), page `/strip`).
  Collapsing remembers the page shown and expanding returns to it.
- Ctrl+Option+B: expanded <-> strip (a hidden window comes back in its last
  mode). Ctrl+Option+Shift+B: hide/show. The pages call the `collapse` and
  `expand` commands through `window.__TAURI__` (`withGlobalTauri`); the
  capability grants them to `http://localhost:4000/*` explicitly (build.rs
  declares the app manifest).
- `/strip` (StripLive): free slots, the soonest upcoming timer (mating end,
  foal due, horse ready; `Overlay.next_timer/1`), a `!` badge for matings
  needing a result, and the inbox count; refreshes every 30 s and on changes.
- The frontendDist placeholder (used only by a release build until 6d) waits
  for the server and then loads it.
- Verified here: `cargo build` clean, the shell starts and loads `/` with a
  live socket. Not verified: the hotkeys, the collapse/expand IPC, and the
  strip's placement beside the game (needs Nick).
- Open: where the strip sits (centred right edge may cover game UI) and its
  size; easy to change after use.

## 6d as built (2026-12-09)

- `app/scripts/package.sh`: `MIX_ENV=prod` deps, compile, `assets.deploy`,
  `mix release gorgon --path src-tauri/server` (ERTS included), digest clean,
  then `cargo tauri build --config tauri.bundle.json` (that file adds
  `server/` as a bundle resource, kept out of tauri.conf.json so dev builds
  do not need it).
- Not a Tauri "sidecar" (externalBin wants one binary; a release is a
  folder): the shell runs `Resources/server/bin/gorgon start` itself
  (`server.rs`) with `PHX_SERVER=true`, `PORT=4000`,
  `RELEASE_DISTRIBUTION=none` (no epmd), output appended to
  ~/Library/Logs/GorgonBreeding/server.log. It polls 127.0.0.1:4000, then
  navigates the window from the "starting" placeholder to `/`. On quit:
  SIGTERM, SIGKILL after 5 s. Debug builds never start a server.
- Prod config (runtime.exs): the dev database file (shared with the mix
  tasks), a secret key generated once in Application Support, bound to
  127.0.0.1, `check_origin` localhost/127.0.0.1, no SSL.
- Verified here: package built; launching the app started the server in ~3 s
  (migrations up, 127.0.0.1:4000), the window loaded the pages with a live
  socket; quitting stopped it (port free, no server or epmd left).
- Limits: unsigned (fine on this Mac); paths and code are fixed at build
  time, so rebuild after changes; if the app is force-killed, its server
  keeps running and the next launch reuses it.

## 6e as built (2026-12-09)

- Nick's choices: the verdict thresholds as proposed; a separate **Wild** tab;
  the strip shows a `N wild` badge that expands straight to Wild; sex, breed
  shown and headgear are entered on the card (breed prefilled with the
  rule's guess).
- `Gorgon.Engine.Hunt.evaluate/5` (pure) judges a genome as if it joined the
  active horses, reusing `Stable.evaluate` (its `loss` there is the gain,
  its `unique` the missing alleles) and `Stable.release` (the horse it would
  replace when no slot is free). Sex unknown: judged both ways.
  `Engine.hunt/2` adds the breed guess, predicted stats, and a 1,000-foal
  `Plan.rank` of its best pair (chance to beat the best colt / filly).
  About 0.15 s per candidate, so nothing is cached.
- `Gorgon.Overlay.Wild`: candidates are found by their export's file name
  (`Genes_WildHorse.txt` or the archived `Genes_WildHorse_<UTC>.txt`), so a
  candidate later linked to a stable horse (same genome exported under its
  name) still shows, as captured. Entries live in `docs/data/wild_horses.csv`
  (`candidate,seen_at,sex,breed,horns,decision,captured_as,notes`), written
  on the first edit.
- `mix gorgon.import` re-imports `archive/wild_horses/` as candidates, so a
  rebuilt database keeps them.
- Shell: `expand` takes an optional page path (only plain `/page` paths
  are accepted).
- Not done: the Inbox does not yet prefill a captured horse's headgear from
  its Wild entry.

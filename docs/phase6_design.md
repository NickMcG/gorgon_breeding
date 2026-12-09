# Phase 6: Overlay UI — Design (draft for review)

Status: proposal, 2026-12-08. Nothing here is built yet. Decisions marked
**(choose)** need Nick's answer; each has a recommendation.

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

## Questions for Nick

1. Keep the CSVs as the source of truth, with the UI writing them? (recommended: yes)
2. Add `started_at` to matings.csv for countdowns? (recommended: yes)
3. Screenshot values: confirm each import with **Keep** (recommended), or
   write unflagged reads automatically and only ask about flagged ones?
4. Collapsed strip, and its content: slots, next timer, inbox count?
5. Branches: main still holds only the initial commit; phases 1–5 are stacked on
   unmerged branches (phase4/solver holds them all). Merge phase4/solver
   into main before starting `phase6/overlay`? (recommended: yes)

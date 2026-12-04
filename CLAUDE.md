# Gorgon Breeding Program

A Mac overlay app that helps Nick plan horse breeding in Project: Gorgon.
Goal for the first breeding line: a **Standardbred** with every stat at 100
(Intelligence lowest priority, high or low both fine), **short**, with
**horns or antlers**. Bees and other breedables come later via species profiles.

Full design doc (source of truth for decisions): docs/design.md
(exported from https://claude.ai/artifact/Ecyio5ZWEzTfAYR6hGLb3p).

## Working with Nick

- Design before implementation; propose before large changes.
- Nick values factual accuracy. Say when something is a hypothesis vs verified,
  and correct earlier claims explicitly when data overturns them.
- Treat his real files as test fixtures; turn every verified game rule below
  into a test.

## Stack and environment (macOS, arm64, native; no Docker)

- Elixir/Phoenix LiveView + Ecto/SQLite (`ecto_sqlite3`), Tauri v2 window shell.
- Rust via rustup; Erlang/Elixir via asdf **0.15** (use `asdf local`, not `asdf set`).
  Pin versions in `.tool-versions` and `rust-toolchain.toml`.
- Tauri CLI via `cargo install tauri-cli --version '^2.0.0' --locked`; no Node.js.

## Data locations on Nick's Mac

- Game exports: `~/Library/Application Support/unity.Elder Game.Project Gorgon/Reports`
  (`Genes_<Entity>.txt`). The app only reads this folder, except that uncaptured
  wild horse exports (`Genes_WildHorse.txt`) are archived after import so the
  game can export the next one. Never delete anything there.
- Sample exports + stats: `~/Dropbox/Mac/Documents/Code/gorgon_genetics/sample_data`
  (17 full genomes, `horses.csv`, `horn_combos.csv`, `selector_combos.csv`).
- Gene definitions: `~/Dropbox/Mac/Documents/Code/gorgon_genetics/gene_definitions`
  (`horse_genes_chrNN.json`: gene, effectDominant, effectRecessive, appearance, breed, notes).

## Export format (v1.0)

`[Overview]` (Format, Character, Entity, Genome=Horse) then `[Genes]`, one line
per chromosome `NN=` with space-separated groups of 4 states (last group may be
2). States: D (dominant), R (recessive), x (mixed), ? (unknown, below max skill).
Horse genome: 48 chromosomes, 1,576 positions. Coordinates like `08B2`
(chromosome, group A-L, index 1-4). Exports do not mark mutations. A newer
export of a horse only fills `?` positions; known positions never change.

## Verified rules (from Nick's data; keep as tests)

- Inheritance: each parent passes one allele per position, 50/50, positions independent.
  Calibration on the 6 known foals (42 stat gene scores vs exact parent
  distributions): mean z 0.01, sd 0.99.
- **Mixed genes express their dominant effect** (stats and breed switches).
- Layout: CR 1-8 universal (CR 4 unused). Breed cycles of 4 chromosomes:
  switch (20) + 28 + 42 + 42. Switches: Standardbred 9, Kurbone 13, Ilmarian 17,
  Plateau Pony 21, Satincoat 25, Statehelm 29, Blanketed 33, Leopard 37, Paint 41, Calico 45.
- Breed rule: breeds are checked in priority order; first whose switch has at
  least its threshold of D-or-x wins. Standardbred is first, threshold 12 of 20
  (fits all 33 labelled horses). Statehelm likely next, threshold 15-17. Rest unknown.
- Stats are fixed at birth. Stat effects are on every chromosome except CR 4.
  Count genes on CR 1-8 plus the active breed's 4 chromosomes:
  `stat = clamp(0, 100, base[breed][stat] + ~4 * (positive - negative))`
  (15-horse fit: +4.13 / -3.31 per gene, typical error 3.5). Bases:
  Standardbred T20 To21 R12 E40 F38 I5 V17; Plateau Pony Temperament <= -36
  (cap 30), To5 R43 E7 F42 I6 V13; Statehelm T20 To36 R28 E17 F23 I11 V15.
  Calico/Blanketed bases come from one horse each (unverified).
- Virility (male) and Fertility (female) are the same stat.
- Parentage: a zero-conflict parent pair identifies parents reliably
  (220 = 188 x 207, 221 = 188 x St Female, 223 = 188 x 220, 224 = 188 x 221).

## Open hypotheses (not verified)

- Height ("Scale": CR 3 + breed 4th chromosome positions 1-28): no rule found.
  The two-axis idea (breed-scale dominance raises, CR 3 dominance lowers) fit the
  first 3 Standardbreds but got both later same-breed pairs backwards
  (211 > 218 and 210 > 215 in height). Likely position-weighted. Height is
  recorded as relative comparisons; see docs/data/horse_stats.csv.
- Horns ("Horn": CR 8 + breed 4th chromosome positions 29-42): 59 failures,
  no successes. 08B2, 08C1, 08E1 are D in every horse, but ~13% of positions
  are fixed stable-wide, so this is weak evidence.
- Calico "+2 per stat increase" is untested (one Calico).

## Stable state (2026-12-03)

- Per-horse sex, breed, parents and in-game stats: docs/data/horse_stats.csv
  (199 and 223 stats not yet recorded). Genomes are in sample_data.
- Free stable slots: about 4 after the 2026-12-03 releases (confirm with Nick).
  Released 2026-12-03: 211, 218, 210, 215 (weak males; none carried an allele
  unique in the stable). 4 slots freed. Keep 207 (mares are scarce) and all four wild horses
  (Wild Horse Cl Female alone carries 19 unique alleles). Before any release, record
  height vs 197, coat, markings, mane and effects in docs/data/horse_stats.csv.
- No pregnancies. Latest foals (born 2026-12-03): 225 = 188 x 199 (male Plateau
  Pony), 226 = 197 x 201 (male Standardbred).
- Strongest horses: 197 (six-stat total excl. Intelligence 485), then 226 (435).
  Both male: there is still no strong Standardbred mare to breed back to 197.

## First prospective test of the model (225, 226)

Predicted from genomes before stats were seen (15-horse fit, mixed = dominant):

| Stat | 225 pred / actual | 226 pred / actual |
| --- | --- | --- |
| Temperament | 0 / 0 | 59 / 66 |
| Toughness | 37 / 37 | 48 / 46 |
| Ruggedness | 63 / 57 | 70 / 71 |
| Enthusiasm | 57 / 58 | 78 / 76 |
| Friendliness | 80 / 84 | 87 / 91 |
| Intelligence | 33 / 34 | 47 / 43 |
| Virility | 48 / 47 | 75 / 85 |

- Mean absolute error about 3 points. Parentage: 0 conflicts for both.
  Breed rule held: 226 CR 9 D+x = 15 (Standardbred), 225 = 10 (Plateau Pony).
- Watch: 226 Virility +10 over prediction (197 was also under-predicted on
  Virility); Friendliness came in +4 on both foals.
- These two foals are good regression fixtures for the engine.

## Build phases

0. Overlay spike (spike/overlay): done; checklist passed beside the windowed game 2026-12-02.
1. Importer + registry (app/, branch phase1/importer): `mix gorgon.import`, SQLite
   schema, fixtures in app/test/fixtures. Dev DB lives outside Dropbox in
   ~/Library/Application Support/GorgonBreeding/. Wild exports archive to /archive (gitignored).
2. Single-generation engine (app/, branch phase2/engine): `mix gorgon.predict SIRE DAM [--save]`,
   `mix gorgon.backtest`. Saved predictions are compared with the foal on import.
   Back-test 2026-12-04: breed guess right 5/6; stats inside 10-90% range 24/35
   (ranges too narrow: they use the in-sample error 3.5; out-of-sample is ~6).
3. Learning (stat fit, breed thresholds, trait pattern finder, versioned `model_fit`).
4. Solver + planner. 5. Stable management/culling. 6. Real overlay + watcher + packaging.

Reference analysis scripts from the design phase: docs/analysis/ (Python, read-only reference).

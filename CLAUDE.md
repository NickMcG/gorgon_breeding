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

- Height ("Scale": CR 3 + breed 4th chromosome positions 1-28) may be a
  two-axis graduation: breed-scale dominance raises, CR 3 dominance lowers.
  Based on 3 horses only. Heights are recorded as relative comparisons.
- Horns ("Horn": CR 8 + breed 4th chromosome positions 29-42): 59 failures,
  no successes. 08B2, 08C1, 08E1 are D in every horse, but ~13% of positions
  are fixed stable-wide, so this is weak evidence.
- Calico "+2 per stat increase" is untested (one Calico).

## Stable state (2026-11-30)

- 2 free stable slots; every plan must respect slots and suggest a cull.
- Pregnant: 201 (sire 197), 199 (sire 188), bred 2026-11-30.
- Strongest horse: Baby Horse 197 (male Standardbred, near-clarified).

## Build phases

0. Overlay spike (spike/overlay): **done 2026-12-02**, verified by Nick with the
   game windowed. Docked always-on-top right edge, Ctrl+Option+B toggle (no macOS
   permission prompts needed), Reports listing + newest Entity, 2 s poll updates.
1. Importer + registry (mix task, SQLite schema, fixtures from sample_data).
2. Single-generation engine (offspring distributions, breed, mutations, parent suggestion).
3. Learning (stat fit, breed thresholds, trait pattern finder, versioned `model_fit`).
4. Solver + planner. 5. Stable management/culling. 6. Real overlay + watcher + packaging.

Reference analysis scripts from the design phase: docs/analysis/ (Python, read-only reference).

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
- Game screenshots: `~/Library/Application Support/unity.Elder Game.Project Gorgon/Screenshots`
  (`Gorgon-<UTC timestamp>Z.png`, 3456x2168, also holds non-horse shots). After a
  stable-preview screenshot is imported with no low-confidence flags, it is moved to
  the macOS Trash (recoverable). Flagged shots and non-horse shots are never moved.
  Preview standard: beige background, normal light, settings menu closed, stable
  window tall enough to show all seven stats. A 197 shot each session checks scale
  (197 width = 167 px in the 751x462 preview panel). Shot order does not matter
  (2026-12-10): a shot imported with no 197 shot within 3 h is measured again when one
  arrives. After a camera move (zoom), take a new 197 shot: sizes are then relative to
  it (flag `camera_changed`, height still recorded). 2026-12-10 session: 197 = 159 px. Plateau Ponies (pale) need the
  black background: on beige their outline is flagged faint and measures 5-10% narrow.
- Saved horse images: `docs/data/horse_images/<date>/` (half-size crop of panel +
  info, silhouette mask) and `docs/data/horse_images/screenshots.csv` (one row per
  imported preview: size relative to the session's 197 shot, stats read, flags). This
  is the durable record once originals are in the Trash.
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
  least its threshold of D-or-x wins. From 35 labelled horses (2026-12-04,
  `mix gorgon.fit breeds`, 25 feasible orders): Standardbred threshold exactly 12;
  Statehelm 15-18; Plateau Pony <= 17. Forced: Standardbred before Blanketed and
  Plateau Pony; Statehelm before Plateau Pony. Correction: "Standardbred is
  checked first" is NOT shown by the data; Statehelm (at threshold 18) or Calico
  may come before it. Blanketed and Calico thresholds are open. Breeds fit #5
  (36 horses, adds 1267 as the first Ilmarian): a Standardbred is certain only with
  Statehelm switch <= 17 and Calico switch <= 14 showing D or x (in orders where
  either is checked first). 197 and 226 have Calico 14, so some of their foals
  are uncertain.
- Stats are fixed at birth. Stat effects are on every chromosome except CR 4.
  Count genes on CR 1-8 plus the active breed's 4 chromosomes:
  `stat = clamp(0, cap, base[breed][stat] + w[stat] * (positive - negative))`.
  Active fit #3 (19 horses, 2026-12-04): w = T 4.89, To 4.05, R 3.94, E 3.37,
  F 4.56, I 3.33, V 5.11; out-of-sample error 4.13. Bases: Standardbred T23 To28
  R19 E47 F43 I12 V18; Plateau Pony T <= -34 (cap 30) To12 R50 E20 F45 I16 V11;
  Statehelm T25 To44 R34 E25 F28 I15 V22. Calico/Blanketed bases come from one
  horse each (unverified).
- Virility (male) and Fertility (female) are the same stat.
- Parentage: a zero-conflict parent pair identifies parents reliably
  (220 = 188 x 207, 221 = 188 x St Female, 223 = 188 x 220, 224 = 188 x 221).
- The stable preview shows Father/Mother only for parents still in the game's
  records: 201's father is 188 and 207's mother is Wild Horse Female 02B1 (the other
  parent is not shown). Both have 0 single-parent conflicts.
- Mating chance (verified 2026-12-04, 12/12 readings exact, sires 188 and 223 with
  six mares; V = sire Virility, F = dam Fertility):
  `success% = 42 + (V + F)/4`, `male% = 50 + (V - F)/2`.
  The game shows both when a pair is picked, without committing; readings are in
  docs/data/matings.csv (result `checked`).
  Update 2026-12-09 (4/4 readings exact, sires 223, 226, 227, 228 with 207): the
  success base is now 52, not 42 (+10, slope unchanged), and **male% is capped at
  80** (85.0 and 81.5 both showed 80.00). Nick's Animal Husbandry skill gives a
  mating bonus (+7% now, recently up from +6%; next +1% in 19 skill levels), which
  explains at most 1 of the 10 points; the other +9 is unexplained (Nick: no buff,
  food or stable upgrade; the 12-04 skill bonus was not noted). Hypothesis (Nick):
  the real-world moon phase, which the game uses for other things (e.g. mutation
  chance). 12-04 was a waning crescent, 12-09 a new moon (computed). Test: re-read
  223 x 207 (63.50 on 12-09) at other phases; a drift back toward 53.50 supports
  it. The base is config `mating_success_base` (dated entries).
  2026-12-11 (Nick, after the in-game moon phase changed): 197 x 02B1 read 72.75, the
  base-42 value exactly (base 52 said 82.75), so the +10 is gone. Moon age (computed):
  12-04 ~24.8 days (42), 12-09 ~0.3 and 12-10 07:26 ~0.9 (52), 12-11 ~2.3 (42). This
  supports the moon hypothesis: the bonus looks tied to the new-moon phase only, not
  scaled by phase. Still unverified: when exactly the bonus starts and ends. A male floor at
  20 and a success cap are untested.
- Timing (Nick, 2026-12-07, unmodified values read in game): a mating takes 3 h 24 min
  (stallion and mare both busy); gestation 3 days; recovery 2 h 38 min (a stallion
  after any mating attempt; a mare after a failed attempt or after foaling). Foals
  can breed at birth. Gestation can be modified; planning uses these base values.
  A full round for a mare: 3 h 24 min + 3 days + 2 h 38 min = 3 days 6 h 2 min.
  A stallion can cover a new mare every 6 h 2 min. Time is set by pregnancies.
  Correction (2026-12-11, one reading, hypothesis): after a **successful** mating the
  stallion seems to recover about 4 h 42 min, not 2 h 38 min. 227 x 221 (started ~06:01,
  pregnant) showed 227 ready at ~14:07 (app said 12:03); 197 after the failed 197 x 220
  (05:43) was ready by 12:05 as predicted, and so was mare 220. Config
  `sire_success_recovery_minutes` 282 (timers only; the planner's 6 h 2 min cadence is
  unchanged). Confirm on the next successful mating: read the stallion's ready time.
- Stable (Nick, 2026-12-07): 24 slots; 3 hold non-breedable animals (2 combat pets,
  1 mount: a non-breedable Standardbred, stats 73/69/100+/100+/100+/53/83). Slots
  can be added rarely and permanently. 4 free on 2026-12-07.
- Open-mating cap (Nick, 2026-12-10): at most 5 mating attempts plus pregnancies open
  at once (6 after 9 more Animal Husbandry levels); config `max_open_matings`. Matings
  that can start = min(free slots, cap - open); the planner, Now page and strip use it.
  227 x 199 on 2026-12-10: chances shown matched the formula (74.25 / 59.50).
- Matings can fail: 197 x 199 and 226 x 201 produced no foal on 2026-12-04 (the
  draw is random). Failures before that date were not recorded.

## Open hypotheses (not verified)

- Height ("Scale": CR 3 + breed 4th chromosome positions 1-28): no rule found.
  The two-axis idea (breed-scale dominance raises, CR 3 dominance lowers) fit the
  first 3 Standardbreds but got both later same-breed pairs backwards
  (211 > 218 and 210 > 215 in height). Likely position-weighted. Height is
  recorded as relative comparisons; see docs/data/horse_stats.csv.
- Horns ("Horn": CR 8 + active breed's 4th chromosome positions 29-42, the gene
  table's 160 "Horn" genes). One success so far: 1267 (antlered Ilmarian, see
  below). `mix gorgon.traits headgear --breed Standardbred` (2026-12-06, 41 horses,
  1 success) leaves for a Standardbred: recessive at 08B2 (the only CR 8 rule left;
  1267 is the only horse with R or x there, and no horse in the stable carries it,
  so it needs an outside horse); recessive at 12H4 (carriers incl. male Bl Male),
  12I1, 12I2 or 12J3 (mare carriers only); or at least 13 of 14 Standardbred horn
  positions expressed. 08C1 and 08E1 are ruled out by 1267. "08B2 recessive gives
  headgear on any breed" fits all 41 trials, but rests on one success, and the
  Ilmarian-block rules fit equally well (1267 is the only Ilmarian). Rules outside
  these families (one position, two together, at least k of a block) are not tested.
  Record each horse's result in horse_stats.csv `horns`: `none`, or the headgear
  seen (e.g. `unicorn horn`, `deer antlers`); it feeds the `headgear` (any),
  `horn` and `antler` traits. Use `mix gorgon.traits headgear --breed X`.
  Check 08B2 on every new wild capture: an R or x there is worth keeping.
- Headgear may be breed-specific (Nick's sightings, unverified): deer antlers on
  Ilmarian, moose-like antlers on Kurbone, unicorn horns on Standardbred or
  Statehelm (not sure which). Fits the per-breed horn blocks: each breed's block
  may encode its own headgear, so for a Standardbred the target is likely a
  unicorn horn, decided by CR 8 + the Standardbred block (12H1-12K2).
- Antlers: Baby Horse 1267, an antlered Ilmarian bought 2026-12-04 (breeder Lakini),
  husbandry "Pet Only (No Breeding)". Correction: its genes are visible after a game
  restart (full genome imported 2026-12-06); it still cannot be bred. Marked released
  2026-12-06: moved to another of Nick's characters, so it can come back for more
  screenshots. Its genome and stats stay in the registry as a trial; visuals in
  horse_stats.csv come from four shots (head-on and both sides). Ilmarian switch CR 17:
  1267 has only 7 of 20 D/x, so the Ilmarian threshold is <= 7; Ilmarian is checked
  after Standardbred, Statehelm and Plateau Pony (breeds fit #5, inactive until Nick
  approves).
- Calico "+2 per stat increase" is untested (one Calico).

## Stable state (2026-12-03)

- Per-horse sex, breed, parents and in-game stats: docs/data/horse_stats.csv
  (all active horses recorded as of 2026-12-04). Genomes are in sample_data.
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
- Second out-of-sample check (2026-12-04): 199 and 223 stats, also outside the
  15-horse fit. Mean absolute error 3.7. Friendliness was again under-predicted
  (199 +10, 223 +4): 4 of 4 out-of-sample horses came in high. Virility was
  over-predicted on both (199 -2, 223 -4), so the Virility pattern is not
  consistent. Check per-stat bias in the Phase 3 refit.
- Third out-of-sample check (2026-12-07, fit #3, from each foal's own genome): 227
  (197 x 199, male Sb) mean abs error 2.5, 228 (226 x 201, male Sb) 2.3; largest
  misses Virility +5 (227), Intelligence -4 (228). Friendliness +3 and 0, so the
  "Friendliness comes in high" pattern weakens (6 of 6 now >= 0). Scores 387 and 422:
  neither beats 197 (490). The preview's "Stabled" date on both is 12/04/2026 (the
  mating date, not the birth on 12/07).

- Fourth out-of-sample check (2026-12-10, from each foal's own genome, active fit): 229
  (197 x 220, male Sb) mean abs error 1.6, 230 (226 x 221, male Sb) 2.7; largest miss
  Ruggedness +5 and Intelligence +5 (230). Breed rule held for both. Scores 281 and 298:
  weak colts, release candidates once their visuals and height are recorded (first
  reads 0.83 and 0.82 x 197, scale unchecked: no 197 shot within 3 h).

## Build phases

All phase branches (spike/overlay, phase1-4, phase6/overlay) were merged into `main`
and deleted locally and on GitHub on 2026-12-10 (Nick). New work goes on a branch
from `main`. Branch names below are historical.

0. Overlay spike (spike/overlay): done; checklist passed beside the windowed game 2026-12-02.
1. Importer + registry (app/, branch phase1/importer): `mix gorgon.import`, SQLite
   schema, fixtures in app/test/fixtures. Dev DB lives outside Dropbox in
   ~/Library/Application Support/GorgonBreeding/. Wild exports archive to /archive (gitignored).
2. Single-generation engine (app/, branch phase2/engine): `mix gorgon.predict SIRE DAM [--save]`,
   `mix gorgon.backtest`. Saved predictions are compared with the foal on import.
   Back-test 2026-12-04: breed guess right 5/6; stats inside 10-90% range 24/35
   (ranges too narrow: they use the in-sample error 3.5; out-of-sample is ~6).
3. Learning (branch phase3/learning): `mix gorgon.fit [--dry-run|--list|--activate ID]`
   refits stats (floor/cap readings as bounds; error = leave-one-horse-out).
   2026-12-04 refits on 19 horses: fit #2 one global weight (+4.355 / -3.083,
   out-of-sample 4.66); fit #3 one weight per stat (T 4.89, To 4.05, R 3.94,
   E 3.37, F 4.56, I 3.33, V 5.11; out-of-sample 4.13, back-test 34/42). The first
   out-of-sample estimate of ~6 (from two wild horses) was too pessimistic.
   No breed-wide Statehelm Ruggedness penalty: 3 of 4 Statehelms agree, Wild Horse
   St Female is ~17 low on her own. Gene table: no position trades a + in one stat
   for a + in another, so one genome maximises every stat at once; the model puts
   every Standardbred stat's ceiling above 100. Fit #3 activated 2026-12-04 (Nick).
   Refit 2026-12-08 on 22 horses (adds 227, 228, 1267): fit #6 saved inactive (active since
   2026-12-08, per the fit archive; activated outside these sessions' commands), weights
   within 0.1 of fit #3, bases within 2, out-of-sample 3.92 (fit #3: 4.13), every
   per-stat bias within 0.5 (the Friendliness under-prediction is gone). Fit #3's error
   on the 22 horses is 2.9. Breeds refit on 38 labelled horses: identical to #5.
   A breed comparison command (bases, gene counts, ceilings) is deferred to a later
   phase. `mix gorgon.import` now also reads docs/data/matings.csv (checks shown
   chances against the formulas); `mix gorgon.predict` shows mating chances.
   Breeds fit #4 (activated 2026-12-04, Nick): every feasible order; a predicted
   breed is `rule` only when all orders agree. `mix gorgon.traits horn|antler`:
   trait pattern finder. `mix gorgon.screenshots [--keep|--dry-run|--recheck-flagged]`:
   screenshot importer (Swift helper app/priv/native/preview_scan.swift, built on
   first use; Vision OCR). Dry run 2026-12-04 on 25 shots: every stat read matched
   horse_stats.csv (Vision skips lone digits; a second high-contrast read of the
   label + value fixes them). Reference = median width of clean 197 shots within 3 h;
   a 3-hour window can straddle a camera move, so take a 197 shot right after moving it.
   Extra views (camera rotated for coat/markings/headgear): `--view FILE` gives a
   full-size crop and the name/stat checks but no size. The preview camera only
   rotates around the vertical axis (no tilt). A silhouette wider than 0.8 x its
   height is flagged `not_head_on`.
4. Solver + planner (branch phase4/solver). Nick's choices 2026-12-07: score = six
   stats capped at 100 + 0.1 x Intelligence; headgear only as a what-if; build the
   target solver and one-generation pair ranking first, the two-generation look-ahead
   after. `mix gorgon.target [--assume 08B2=R] [--positions]`: wanted state per
   position (no position trades stats; the CR 9 switch has no stat effects, so
   12-of-20 costs nothing), per-stat ceilings and surplus, alleles nobody carries.
   2026-12-07 (fit #3): ideal ceilings 116-136 (Intelligence 148); with only the
   stable's alleles Toughness tops out at 88 (7 Toughness alleles carried by no
   active horse: 01A2 R, 03B4 R, 03J2 R, 10B1 D, 11G1 D, 11J3 D, 12E3 R), so
   Toughness 100 needs an outside horse. `mix gorgon.plan [--top N] [--sire X]
   [--dam Y]`: every legal pair ranked by the expected score of the next foal
   (0 if not Standardbred), P(beats best colt / filly), expected wanted positions;
   mares marked `pregnant` or `pending` (mating in progress) in matings.csv are left out;
   each holds a stable slot (Nick, 2026-12-07: pregnancies and mating attempts take slots). `mix gorgon.plan --ahead
   [--foals N]`: two-generation look-ahead. A round (~3 days) breeds one mare per
   free slot; round value = sum of the k best mares' best matings (k = free slots).
   Each pair's gain = how much a simulated foal raises it (filly as a new mare,
   colt as a better sire), estimated with the fast closed-form Expect (agrees with
   the simulation within ~7 points of value and 0.03 of breed chance on all 56
   pairs, 2026-12-07). Suggests one mating per mare; sires within 2 standard
   errors are ties, won by the better next foal. First run (2026-12-07, fit #3 +
   breeds #5, 4 slots): all gain comes from fillies bred back to 197 (no colt beats
   197 for any mare); suggested 197 x 220, 197 x 221, 197 x 02B1, 197 x 207.
   Breed chance with several feasible orders: an uncertain foal takes the breed of
   one order drawn at random (orders equally likely); before 2026-12-07 it was
   the majority over orders.
   Planned (Nick's idea, 2026-12-07): "gene hunting" mode. Export a wild horse's
   genes in the field (Genes_WildHorse.txt) and have the app say, before capture,
   whether it carries anything worthwhile: target alleles no active horse carries
   (e.g. the 7 Toughness alleles), alleles held by only one horse or one sex,
   headgear candidates (08B2 R), and how its foals with the best partner would
   score. Builds on gorgon.target's availability check. Deferred until the overlay
   UI exists (Phase 6), so it can run beside the game (Nick, 2026-12-07).
5. Stable management (branch phase4/solver for now). `mix gorgon.stable [--free N
   [--allow-allele-loss]] [--mares K]`: per horse its best mating, `loss` (drop in the
   round value of the K best mares' best matings without it; K = config
   `stable_mares_per_round`, 4), wanted alleles no other active horse carries (and
   last of its sex), headgear candidates carried (config `headgear_candidates`,
   unverified; `*` = only carrier), verdict keep / check alleles / candidate.
   Nick's choices 2026-12-07: unique alleles are flagged, never decided for him; wild
   and bred horses are judged alike (wild horses matter because they bring random,
   possibly missing alleles). `--free N` releases one at a time, smallest loss first,
   never the last carrier of a wanted allele or headgear candidate unless allowed, and
   reminds to record visuals first. First run (2026-12-07): only 3 wanted alleles are
   unique (Bl Male 01A1 R Temperament, 02B1 12H1 D Intelligence, St Female 02H1 R
   Virility); Cl Female is the only carrier of headgear candidate 12I1.
   `mix gorgon.mating SIRE DAM RESULT [--foal NAME] [--success X --male Y]`: records a
   result in matings.csv (short names like 197 or 02B1 work; an open pending/pregnant
   row for the pair is updated in place; keeps the file's CRLF line endings).
6. Overlay UI (branch phase6/overlay; design and Nick's answers in docs/phase6_design.md).
   6a (2026-12-08): `cd app && mix phx.server`, open http://localhost:4000. Pages: Now
   (matings in progress with countdowns and Pregnant/Failed/Born buttons, horses busy
   or recovering, free slots, next suggested mating with Start), Plan (background
   look-ahead, 400 foals, refreshed 2 s after any change; ~1 min), Stable (verdicts,
   Release with warnings), Horse (stats beside the model, looks, images). Buttons write
   matings.csv / horse_stats.csv (config `data_dir`) and re-import. matings.csv has a
   `started_at` column (local time; `mix gorgon.mating --at`; blank on older rows, which
   get no countdown). Fits are archived in docs/data/model_fits (JSON + active.json),
   written on save/activate/import and loaded on import.
   6b (2026-12-09): with `mix phx.server` running, a watcher (FSEvents) imports new
   `Genes_*.txt` (a wild export is archived) and new screenshots as they arrive,
   and catches up at start. Screenshots are imported in review mode: Inbox page
   (`/inbox`), one card per shot with the crop, flags, and a form (sex from the
   Virility/Fertility label, breed, parents, stats beside the screen read and the
   model, looks, height wording from the size vs 197). A value already in
   horse_stats.csv wins over the screen. **Keep** writes the row (new horse: new
   row, and its parents' open mating is marked `foal`), then trashes the original
   only if the shot has no flags; **Dismiss** writes and moves nothing. The inbox
   also lists active horses with genes but no stats, and import warnings/errors.
   `mix gorgon.screenshots` still works as before (no review).
   6c (2026-12-09): Tauri shell in app/src-tauri (from the spike). Run the server
   (`cd app && mix phx.server`), then `cd app/src-tauri && cargo tauri dev`. Two
   modes: expanded (docked right, 400 pt, full height) and a strip (72 x 240 pt,
   no title bar, right edge, top a quarter of the way down (`STRIP_TOP` in lib.rs; Nick 2026-12-09): free slots, next timer, `!` = matings
   needing a result, inbox count). Ctrl+Option+B switches (the ⇥ tab-bar button
   collapses, a click on the strip expands); Ctrl+Option+Shift+B hides/shows.
   Shell-only buttons show only inside the shell (`window.__TAURI__`).
   6d (2026-12-09): `app/scripts/package.sh` builds
   app/src-tauri/target/release/bundle/macos/Gorgon Breeding.app (~41 MB): a prod
   release (with ERTS) bundled as a resource; the app starts it on launch (local
   only, 127.0.0.1:4000; log ~/Library/Logs/GorgonBreeding/server.log), loads the
   pages when it answers, and stops it on quit. If port 4000 already answers
   (`mix phx.server`), it uses that server instead. It shares the dev database,
   so the app and `mix gorgon.*` see the same data. Paths (docs/data, Reports,
   Screenshots) are fixed at build time: rebuild after moving the repo, and after
   code changes. Dev workflow (`mix phx.server` + `cargo tauri dev`) unchanged.
   Nick pinned the built app to the Dock (2026-12-09); the pin survived a rebuild
   (verified). Placeholder icon: 197's head (docs/icon.png, app/scripts/make_icon.swift).
   6e (2026-12-09): gene hunting. A `Genes_WildHorse.txt` export becomes a candidate
   (as before) and a card on the **Wild** tab (`/wild`): verdict capture / maybe /
   skip (Nick's thresholds: capture = brings a wanted allele no active horse carries,
   or 08B2 R/x, or raises the round value by >= config `hunt_capture_gain` 5;
   maybe = a rare wanted allele (one carrier, or none of its sex) or another headgear
   candidate; else skip), round-value gain (both sexes until set), best mating and
   the chance its foal beats the best colt/filly, the horse it would replace when no
   slot is free, missing/rare/headgear alleles, `?` at missing positions, and its own
   predicted stats. On the card Nick sets sex, breed shown (prefilled with the rule's
   guess), headgear (not checked / none / horn / antlers + kind) and notes; saved to
   docs/data/wild_horses.csv (key = first 8 of the export's hash), with Captured /
   Passed. The strip shows `N wild` (open candidates); clicking it expands to Wild.
   Archived wild exports are re-imported as candidates by `mix gorgon.import`.
   The export file is archived on import whatever the decision. Capture order: capture,
   **rename in game** (a captured horse is called "Wild Horse"), then export genes (the
   named export links to the candidate by genome), then the screenshot. An export
   before renaming is named Genes_WildHorse.txt again and is skipped as a duplicate
   candidate. Headgear of a captured horse is recorded from its screenshots.
   Release suggestion (2026-12-10, Now page): when suggested matings wait only for a
   stable slot (the plan's `round_if_room`: what would start with unlimited slots, cap
   still applied), the Now page names the horses to release (Stable.release: smallest
   next-round loss first, never the last carrier of a wanted allele or headgear
   candidate; never a horse in an open or waiting mating or in config `keep_horses`,
   which holds 207 per Nick's 2026-12-03 decision), warns when height or looks are not
   recorded, and has Release... (confirm). First check: if full, it picks 230, then 223
   and 229 (loss 0 each).
   Stable tab "Free up slots" (Nick, 2026-12-10, e.g. to make room for wild horses):
   buttons 1-5 list the best N to release in order, same ranking and protections, with
   Release... buttons. 2026-12-10 top 5: 230, 223, 229, 228, 226 (all loss 0: 197 is
   every mare's best sire, so the other colts are backups).
   Chances form (2026-12-10, Now page, "Chances shown in game"): pick sire and dam (the
   formula's values show), type the success and male % the game shows, Save. Goes on
   the pair's open `pending` row if its chances are blank (started, not read), else a
   `checked` row ("read in game"); a mismatch with the formula is reported at once.
   Model page (2026-12-10, `/model`): the active stat and breed fits beside a refit on
   the current data (out-of-sample error, weights and bases active -> refit, per-stat
   bias), **Activate refit** buttons (save + activate; Nick's click only), saved
   inactive fits with Activate. The Now page shows a notice while a refit differs from
   the active fit. 2026-12-10: refit on 24 horses (adds 229, 230) out-of-sample 3.79
   (fit #6: 3.92 on 22); weights move < 0.03, Standardbred bases < 0.5. Saved and activated by
   Nick from the Model page on 2026-12-11 as fit #7 (25 horses, out-of-sample 3.79).
   Confirm buttons (2026-12-11): the Tauri webview has no window.confirm (wry 0.58.2), so
   data-confirm buttons silently did nothing in the app; app.js now draws its own dialog.
   Calibration (2026-12-09, each stable horse judged as if new): Bl Male, 02B1 and
   St Female capture (1 missing allele each), Cl Female maybe; colts 226-228 skip.
   Fold-in planner (2026-12-11, Nick's go; `/fold?horse=NAME` or `/fold?wild=ID`, linked from
   Wild cards with missing alleles and every horse page; `mix gorgon.fold NAME|--wild ID`):
   simulates back-crossing the donor's unique wanted alleles (tick fewer to fold fewer) into
   the clarified line. Anchor per sex = best recorded Standardbred score; clarified = >= 0.9 x
   the best. A carrier foal is kept only if the other sex has a clarified anchor (today: fillies
   only, back to 197). Gen 1 = donor x the partner with the best expected foal; each generation
   keeps the first foal of a kept sex carrying every folded allele; done = Standardbred carrier
   predicted >= 0.95 x best score (466); max 6 generations. Recessives then get carrier x
   carrier (sibling of the other sex). Days per foal = 3 days + 6 h 2 min / success chance, one
   foal at a time. Also run with a hypothetical copy of 197 as a mare. First runs (stable horses
   as donors): Bl Male 01A1 R median 95 days today vs 26 with a 197-level mare; 02B1 12H1 D 79 vs
   30. These are model estimates, not verified.

Reference analysis scripts from the design phase: docs/analysis/ (Python, read-only reference).

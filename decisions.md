## 2026-11-30 — Overlay docking and hotkey live in Rust, not the webview

**Decision:** The Tauri window is docked to the right edge of the monitor's work area and the Ctrl+Option+B hotkey is registered in `src-tauri/src/lib.rs`; the window starts hidden and is shown after docking. Toggling re-docks on show.

**Reasoning:** The page is served by Phoenix, so keeping window control in Rust avoids granting the remote page Tauri JS permissions. Using the work area keeps the overlay clear of the menu bar and Dock; starting hidden avoids a flash at the default position.

---

## 2026-11-30 — Spike Reports page polls every 2 s

**Decision:** `ReportsLive` re-lists the Reports folder on a 2 s timer instead of using a file watcher. `OverlaySpike.Reports` is read-only.

**Reasoning:** Good enough to prove the LiveView update path in a throwaway spike; the real watcher is Phase 6. Read-only matches the rule never to modify the game's folder (wild-horse archiving belongs to the Phase 1 importer).

---
## 2026-12-03 — Phase 1 registry design choices (approved by Nick)

**Decision:** New Phoenix app in `app/` (module `Gorgon`). Genomes stored as 1,576-char `DRx?` strings rather than 2-bit packed; sire/dam on `horses` with `parentage_source` instead of a separate `parentage` table. Fixtures (sample exports, CSVs) copied into `app/test/fixtures`; gene definitions into `app/priv/species/horse/genes`; tracking CSVs into `docs/data`. Wild horse exports archive to a gitignored `/archive/wild_horses` in the repo, only with `--archive-wild`.

**Reasoning:** Text states are readable in SQLite/Livebook and size is negligible. Each horse has exactly one sire and dam. Frozen fixtures keep tests stable while `docs/data` keeps changing. Nick chose the in-repo archive.

---

## 2026-12-03 — Horses keyed by name; renames detected by genome

**Decision:** Horse name is the unique key. An export under a new name whose genome exactly equals an existing horse's is not imported; the importer suggests `mix gorgon.rename`. If the match is a wild candidate, it is linked automatically (captured).

**Reasoning:** Nick rarely renames horses, so name keys are simplest; identical full genomes are effectively impossible for different horses, so genome equality is a safe rename signal.

---

## 2026-12-03 — Parent suggestion has no age filter

**Decision:** Zero-conflict parent search considers every opposite-sex horse with a full genome, not only lower-numbered ones as the design script did.

**Reasoning:** Verified on the 19 full genomes: each of 220, 221, 223, 224, 225, 226 has exactly one zero-conflict pair (its recorded parents) and no other horse has any, so the name-based filter is unnecessary and would not generalize.

---

## 2026-12-03 — Dev SQLite database outside Dropbox

**Decision:** Dev DB at `~/Library/Application Support/GorgonBreeding/gorgon_dev.db`; test DB in the system temp dir.

**Reasoning:** The repo lives in Dropbox, and syncing a live SQLite file (with WAL sidecars) risks conflicts or corruption.

---
## 2026-12-04 — Phase 2 engine approach (approved by Nick)

**Decision:** Per-position foal distributions and P(Standardbred) are computed exactly (Poisson-binomial on CR 9). Breed split beyond Standardbred and stat ranges come from a seeded Monte Carlo (reproducible). Every prediction always carries a breed guess, labelled `rule` (verified Standardbred threshold) or `guess` (highest D-or-x switch count among the rest). Stat parameters live in versioned `model_fits` rows, seeded from the 15-horse fit. Predictions can be saved and are compared automatically with the foal when it is imported; `mix gorgon.backtest` does the same for existing foals. CLI only (`mix gorgon.predict`) until the overlay phase.

**Reasoning:** Nick wants every prediction checkable against the real foal so guesses and the model can be validated over time. Exact where cheap, simulation where breed choice and active stat chromosomes are coupled. Stable capacity is not stored yet, so slot checks wait for Phase 5.

---
## 2026-12-04 — Stat ranges include the model's error; out-of-sample error left to Phase 3

**Decision:** Each simulated stat adds normal noise with the active model fit's `error` (3.5, in-sample), so the 10-90% ranges cover model misfit as well as inheritance. Back-test coverage is 24/35 (69%) against a nominal 80%; the error value is not hand-tuned.

**Reasoning:** Inheritance alone is well calibrated (exact z-scores across 42 foal-stats: mean 0.01, sd 0.99), so the narrow ranges come from model error. The right fix is a leave-one-out error estimate in the Phase 3 refit, stored on the new `model_fits` row, rather than an invented number now.

---
## 2026-12-04 — New model fits wait for Nick's approval

**Decision:** `mix gorgon.fit` saves each new fit as inactive and prints a comparison with the active fit. It is only used for predictions after `mix gorgon.fit --activate N`. Until the overlay exists, `mix gorgon.import` and `mix gorgon.predict` print a one-line notice whenever an inactive fit newer than the active one is waiting.

**Reasoning:** Nick approved review-before-use. Saved predictions record which fit made them, so switching fits must be a deliberate, visible step rather than a side effect of a refit.

---
## 2026-12-04 — Screenshot import in Phase 3; visual feature detection deferred

**Decision:** Phase 3 adds a screenshot importer that reads the game's Screenshots folder in place, finds the stable preview panel, reads the horse name and stats with macOS text recognition, measures the horse's size from the head-on view (relative to 197), and saves a small crop of the panel in the repo. Screenshots that are not horse previews are skipped. Automatic detection of coat, mane, markings and horns is a later phase; Nick can have a Claude session describe horses from the saved crops.

**Reasoning:** A test on 4 screenshots showed the preview camera does not rescale horses (197 repeat identical in width and hoof line; 199 and 02B1 measured 7-13% smaller), so size is measurable. Stats reading comes cheaply once name reading exists and can be checked against the 19 recorded horses. Keeping crops from the start lets later feature detection run over every horse, including released ones.

---
## 2026-12-04 — Imported horse screenshots go to the Trash; preview standard is beige

**Decision:** After a stable-preview screenshot is imported without low-confidence flags, the importer moves it from the game's Screenshots folder to the macOS Trash. Flagged and non-horse screenshots stay where they are. The preview standard is beige background, normal light, menu closed; width is the main size measure, height to the top of the head is secondary. The first test screenshots are kept in the gitignored `archive/height_screenshots/`, not committed.

**Reasoning:** Nick asked for cleanup after import; the Trash keeps it reversible, and the saved crop plus outline keep the evidence. Seven shots of 197 across both backgrounds, both lights and two window sizes gave identical width (167 px) and hoof line (±1 px), while the head top moved 15 px with the idle animation. A black background hides black manes and could hide dark horses' outlines, so beige is the default.

---
## 2026-12-04 — Log every mating attempt, including failures

**Decision:** Added `docs/data/matings.csv` (date, sire, dam, result `foal`/`none`/`pending`, foal, notes), seeded with the 8 known successful matings (dated by the foal's stabled date) and the two failures of 2026-12-04. Phase 3 imports it into the existing `pregnancies` table. Saved predictions stay open after a failed mating and are checked against the pair's next foal.

**Reasoning:** Nick believes mating success and foal sex depend on Virility/Fertility. Only successes leave a trace in the game (the foal), so failures must be logged by hand or the rule can never be fitted.

---
## 2026-12-04 — Record the game's shown mating chance

**Decision:** `matings.csv` gains a `success_chance` column for the % the game shows when a pair is picked. Pairs that are checked but not mated are logged too (result `checked`). The chance formula is fitted from these values, not from success/failure counts.

**Reasoning:** The shown % is the probability itself, so each reading pins the formula down exactly; fitting from yes/no outcomes would need many attempts per stat combination.

---
## 2026-12-04 — Mating chance formulas treated as verified rules

**Decision:** `success% = 42 + (Virility + Fertility)/4` and `male% = 50 + (Virility - Fertility)/2` moved to CLAUDE.md's verified rules and become tests in Phase 3. The planner (Phase 4) will compute both for every pair instead of asking Nick to read them.

**Reasoning:** 12 of 12 in-game readings (two sires, six mares) match to the hundredth after Nick corrected two typos. Only a possible cap at high values is untested.

---
## 2026-12-04 — Stat refit method (Phase 3)

**Decision:** `mix gorgon.fit` fits per-breed bases plus +/- gene weights by least squares. Readings of 0 (floor) or at a cap (100+, Plateau Pony Temperament 30) are fitted as one-sided bounds; a base with only such readings is stored as its limit and marked in `bounded_bases`. Both weight variants (split, single) are fitted and the one with the lower leave-one-horse-out error is proposed. The saved fit's `error` is the leave-one-out error, because prediction ranges need out-of-sample error. Caps are game limits carried over, not fitted. Saved fits are inactive until activated.

**Reasoning:** Treating 0 or 100 as exact would bias bases toward the clamp. In-sample error (3.5) made ranges too narrow (back-test 24/35); leave-one-out on 19 horses gives 4.66, and the back-test with it reaches 33/42 (nominal 80%). Split weights beat a single weight only slightly (4.66 vs 4.75), so the sign split is still uncertain.

---
## 2026-12-04 — Per-stat gene weights added as fit variants

**Decision:** The stat fit also tries per-stat weights (`:per_stat`, `:per_stat_single`), stored as `weights.by_stat`; `StatModel` uses them when present. One shared weight per stat (7 weights) wins leave-one-out (4.13 vs 4.66 for one global split weight) and is saved as fit #3; fit #2 stays for comparison. Both await Nick's approval.

**Reasoning:** Nick asked whether Statehelm has a Ruggedness penalty. Implied bases per horse showed no breed-wide penalty (3 of 4 Statehelms agree; Wild Horse St Female is the outlier), but did show Standardbred Temperament genes worth more and Ruggedness genes worth less than the global weight. Leave-one-out guards against the extra parameters overfitting; the 14-weight split version overfits (4.47).

---
## 2026-12-04 — Mating log replaces the unused pregnancies table

**Decision:** Dropped the empty, never-used `pregnancies` table and added `matings` (sire and dam both optional, result `foal`/`none`/`pending`/`checked`, shown success and male chances, notes). `mix gorgon.import` reloads `docs/data/matings.csv` on every run and checks each recorded chance against `Gorgon.Engine.Mating`; `mix gorgon.predict` shows a pair's chances. `StatModel` now creates stat atoms with `String.to_atom` (fits are the app's own data).

**Reasoning:** `pregnancies` required both parents, but the game shows only one parent for 201 and 207, and SQLite cannot relax a NOT NULL column in place. The chance check would have caught both of Nick's typos on 2026-12-04. `to_existing_atom` made a test fail intermittently depending on module load order.

---
## 2026-12-04 — Breed rule fitted as the set of all consistent orders

**Decision:** `mix gorgon.fit breeds` searches every priority order and threshold range consistent with all labelled horses (unknown switch positions may be either state) and saves them as a `breeds` model fit (inactive until approved). With it active, prediction labels a simulated foal's breed `rule` only when every feasible order and threshold gives the same breed, otherwise `guess` (majority over orders with mid-range thresholds). Output shows the certain share of each breed.

**Reasoning:** The data fixes Standardbred's threshold (12) but not its position: Statehelm or Calico may be checked before it. Keeping every consistent order, rather than picking one, means predictions never claim more than the data supports, and new labelled horses narrow the set automatically on the next refit. Also corrects the earlier claim that Standardbred is checked first.

---
## 2026-12-04 — Horn pattern finder: rule families, trials per horse, `horns` column

**Decision:** `mix gorgon.traits horn|antler` tests three rule families against every trial: one position expressed/recessive, two such conditions together, and at least k positions of a block. The profile's `trait_blocks/2` limits rules to CR 8 plus the horse's own breed horn block (positions 29-42 of its 4th chromosome). Unknown positions never eliminate a rule. Trials are merged per horse (its full current genome). `horse_stats.csv` gained a `horns` column (none/horns/antlers) that becomes horn and antler trials; the 15 active horses were set to `none` from the 2026-12-04 screenshots. Surviving single-position rules are listed with male and female carriers in the stable.

**Reasoning:** With no success yet, failures can only narrow the field; showing who could test each surviving rule is the useful output until Phase 4 can plan the crosses. A per-horse column keeps new foals in the trials without editing horn_combos.csv. Rules outside these families are not tested, which the output and CLAUDE.md say.

---
## 2026-12-04 — Combined `headgear` trait

**Decision:** The `horns` column takes `none` or a description of the headgear ("unicorn horn", "deer antlers", ...). Each value feeds three traits: `headgear` (any), `horn` and `antler`; horn_combos.csv rows are failures for `horn` and `headgear`. `mix gorgon.traits headgear` is the main search.

**Reasoning:** Nick has seen different headgear on different breeds (deer antlers on Ilmarian, moose antlers on Kurbone, unicorn horns on Standardbred or Statehelm). If each breed's horn block decides its own style, any success is evidence for its own breed's block, so one combined trait uses every success.

---
## 2026-12-04 — Screenshot importer: Swift helper, Elixir rules, CSV record

**Decision:** Image work is a small Swift command (`app/priv/native/preview_scan.swift`, macOS frameworks only, compiled with `swiftc` on first use into `_build/native`). It finds the plain beige/black preview panel, measures the largest silhouette, runs Vision OCR on the info list, and can move a file to the Trash. Elixir (`Gorgon.Importer.Screenshots`) decides everything else: horse match, the session reference, flags, filling missing stats, saving crops. Each imported preview is appended to `docs/data/horse_images/screenshots.csv` next to its crop and mask.

**Reasoning:** No Python/PIL or ffmpeg is available in the app's environment, and Vision is built in and reads the game font well. Keeping the thresholds in Elixir makes them testable from JSON fixtures. Originals go to the Trash, and the dev DB lives outside the repo, so the CSV plus crops are the only durable record of heights.

---
## 2026-12-04 — OCR fallbacks and name matching

**Decision:** When a stat value is missing after the first OCR pass, the label + value box is read again from a 4x, black-on-white copy. When no panel is found, the whole image is read, so a preview with the menu open or in bright light is reported as a flagged preview (`no_panel`, `menu_open`) rather than passed over as unrelated. Horse names match exactly, or uniquely ignoring case and I/l (OCR reads "Cl" as "CI").

**Reasoning:** In the 2026-12-04 shots Vision skipped 9 lone digits (0, 2, 3, 8). Reading the value cell alone at 4x recovered 3 of them, label + value 6, and label + value in high contrast all 9, each matching horse_stats.csv. Flags (not silent skips) for the other cases keep such files out of the Trash and visible to Nick.

---
## 2026-12-04 — Screenshot flags and the session reference

**Decision:** A preview is flagged (kept, not moved to the Trash) for: no panel, no outline, faint outline (over 15% of non-background pixels within 60 of the background), broken outline (stray pieces over 2% of the area), touching the panel edge, menu open, unknown horse, stats not all read, stats or breed differing from the registry, no clean 197 shot within 3 hours, or 197's width differing from the 167 px baseline by more than 2 px (`camera_changed`). Parent differences are reported only.

**Reasoning:** The thresholds separate the 2026-12-04 shots cleanly: clean beige/black shots have weak-edge 0.02-0.07 and almost no stray pixels; pale ponies on beige are 0.33-0.58. Width is the stable size measure (unchanged across backgrounds, light and window size); height is recorded but noisy because the idle animation moves the head.

---
## 2026-12-04 — Breeds fit #4 activated

**Decision:** Nick activated breeds fit #4 (all 25 priority orders consistent with 35 labelled horses). Predictions now label a breed `rule` only when every feasible order agrees.

**Reasoning:** Approved by Nick after reviewing the fit; it never claims a breed order the data doesn't support.

---
## 2026-12-04 — Panel detection tolerates tall dark horses; panel shape check

**Decision:** A column now counts as part of the preview panel when 1/20 of the band's rows match the background (was 1/4). Any panel whose aspect ratio differs from 751x462 by more than 3% is flagged `panel_shape`.

**Reasoning:** Wild Horse St Female (dark, tall) covered over three quarters of the middle columns, splitting the panel; the importer then missed the info text and called the shot "not a stable preview". With the change every current shot finds the full 751x462 panel and St Female measures 169 px, as before. The shape flag makes any future split visible instead of silent.

---
## 2026-12-06 — 1267 (bought, unbreedable) kept as a trait trial and breed label

**Decision:** Baby Horse 1267's genome and screenshot stats are recorded like any other horse (horses_stats.csv row, horns `deer antlers`), so it counts as the first headgear success and the first labelled Ilmarian. Breeds fit #5 (36 horses) was saved inactive. `mix gorgon.traits` now prints at-least-k families as the range of k still possible, since a success caps k at its own count.

**Reasoning:** A horse that can't be bred still shows how genes map to traits and breed. Its single success removes 08C1 and 08E1 and leaves 08B2 recessive as the only CR 8 rule for a Standardbred.

---
## 2026-12-07 — Extra views and the head-on check

**Decision:** `mix gorgon.screenshots --view FILE` imports a shot as an extra view: full-size crop (`*_view.jpg`), the same name/stat/breed checks, a row in screenshots.csv, no size, and the Trash when unflagged. Standard previews whose silhouette is wider than 0.8 x its height are flagged `not_head_on`.

**Reasoning:** Side and rotated views are needed to describe coat, markings and headgear (1267's white leg is only clear from the side), but the importer measured every preview as if head-on. Head-on silhouettes were 0.48-0.56 wide-to-tall in every standard shot; 1267's side views are about 2:1, so the check catches a forgotten `--view` even when a 197 shot is in the session.

---
## 2026-12-07 — Phase 4 part 1: target solver and pair ranking

**Decision:** The target is solved per position: the state (dominant-shown or recessive) whose stat effect scores higher, with the breed's own switch all dominant and every breed that may be checked first kept below its smallest threshold. Pairs are ranked by the expected score of the next foal, counting other breeds as 0, with the chance of beating the best recorded colt and filly. Score: six stats capped at 100 plus 0.1 x Intelligence (Nick). Headgear is a what-if (`--assume`). Matings gained a `pregnant` result so pregnant mares drop out of the ranking.

**Reasoning:** The gene table has no position that trades one stat for another, so a per-position choice is optimal and needs no search. Ranking by next-foal value is simple and honest about the breed risk; the two-generation look-ahead comes next, built on the same scoring. Reporting alleles that nobody in the stable carries turned up the main limit: Toughness cannot reach 100 without an outside horse.

---
## 2026-12-07 — Re-activating an active fit switched it off

**Decision:** `Learning.activate/1` now sets the chosen fit active by id after deactivating its kind, and a test activates the same fit twice.

**Reasoning:** The old code built a changeset from the loaded struct; when the fit was already active, Ecto saw no change and saved nothing, so the preceding update left no fit of that kind active. This happened to breeds fit #5 (a second `--activate 5`). Nick re-activates it; fits are activated only by Nick.

---
## 2026-12-07 — Two-generation look-ahead: value of a round, not of one pairing

**Decision:** `mix gorgon.plan --ahead` ranks pairs by how much a simulated foal raises the next round's value: the sum of the best matings of the k best mares, k = free stable slots. A filly counts as a new mare, a colt as a possible better sire for each mare. Next-round values use a closed-form estimate (normal approximation of each stat, exact breed-switch distributions). Gains within two standard errors are treated as ties, broken by the next foal's value.

**Reasoning:** Foals breed at birth and stallions are free within hours, so mares and slots limit each 3-day round. The first version measured improvement of the single best pairing; no foal could beat 197 x 201, so every gain was 0. Summing over the mares that will actually be bred rewards good future mothers, which is the bottleneck. Simulating every grandfoal was too slow (~0.5 s per pair vs 0.3 ms for the estimate), and the estimate matches the simulation on all 56 current pairs.

---
## 2026-12-07 — Uncertain breeds: one random feasible order per foal

**Decision:** When the feasible breed orders disagree about a simulated foal, `Predict` now gives it the breed of one order drawn at random (mid-range thresholds), instead of the majority over orders.

**Reasoning:** We don't know which order the game uses, so treating orders as equally likely gives a real probability; the majority vote turned a 60/40 split into a certainty (197 x 221 showed 100% Standardbred; it is about 90%). It also makes the simulation and the fast estimate agree.

---
## 2026-12-07 — Mating attempts hold a stable slot

**Decision:** Matings marked `pending` (attempt in progress) are treated like `pregnant`: the mare is left out of the plan and a stable slot is reserved.

**Reasoning:** Nick confirmed that in the game both pregnancies and mating attempts take stable slots; with this the planner's free-slot count (2) matches the game.

---
## 2026-12-07 — Stable management: loss plus flagged unique alleles

**Decision:** `mix gorgon.stable` judges each horse by `loss` (how much the round value of the K best mares' best matings drops without it) and separately flags wanted alleles and headgear candidates no other active horse carries. `--free N` releases greedily by smallest loss, skipping sole carriers unless `--allow-allele-loss`. Wild and bred horses use the same rule.

**Reasoning:** Nick wants allele losses flagged so he can weigh them himself, and wild horses judged by their alleles like any other horse. Loss reuses the look-ahead's round value so plan and stable agree; it only sees the next round, so a strong backup stallion can show loss 0 (stated in the output).

---

## 2026-12-07 — matings.csv written by `mix gorgon.mating`

**Decision:** A small writer updates an open (pending/pregnant) row for the pair in place or appends a row, rewriting only that line and keeping the file's line ending (CRLF, as saved by a spreadsheet app).

**Reasoning:** Lets Nick record results without hand-editing until the UI exists. In-place updates keep one row per attempt; matching the file's line ending avoids the mixed CRLF/LF file that appending from the shell had produced.

---
## 2026-12-08 — Phase 6 design choices

**Decision:** CSVs in docs/data stay the source of truth, with the UI writing them and re-importing; matings.csv gains `started_at` for countdowns; screenshot reads are confirmed with Keep; a collapsed strip shows free slots, the next timer and the inbox count; phase6/overlay branches from phase4/solver (no merge to main yet). Model fits will also be written to docs/data/model_fits/ as JSON.

**Reasoning:** Nick's answers to the Phase 6 design questions. Fits were the one piece of state that existed only in the SQLite database (outside Dropbox and git), so losing it would lose the active fit and the activation history.

---
## 2026-12-08 — Overlay 6a: pages write CSVs; plan runs in the background

**Decision:** Overlay buttons write matings.csv / horse_stats.csv through line-preserving writers (shared `CsvFile`), re-import, and broadcast a change on PubSub. The look-ahead (400 foals) runs in a background `PlanCache` at start and 2 s after any change; pages show the last finished result. Timers come from a new `started_at` column; rows without it get no countdown.

**Reasoning:** Keeps the CSVs the source of truth (Nick's choice) with one write path for CLI and UI. The look-ahead takes ~1–1.5 min, too slow to run on page load. Times are local because Nick reads the game clock; older rows have only a date, so guessing a time would show wrong countdowns.

---
## 2026-12-09 — Mating success base is dated; male chance capped at 80

**Decision:** `success% = base + (V+F)/4` with the base read from config `mating_success_base` as dated entries (42 from 2026-12-04, 52 from 2026-12-09); `male% = min(80, 50 + (V-F)/2)`. Old readings are checked against the base of their own date.

**Reasoning:** Four readings on 2026-12-09 all sat exactly +10 above the 12-04 formula with the same slope, and both pairs whose male% would exceed 80 showed 80.00. The base changes over time (Animal Husbandry gives part of it), so a single constant would make old or new readings fail; dated entries keep all 16 readings checkable. The 80 floor-side symmetry (20) is not applied because nothing tests it.

---
## 2026-12-09 — 6b: screenshots imported in review mode; Keep writes the CSV

**Decision:** The watcher imports screenshots with `review: true`: images and the screenshot record are saved, but no stats are filled in and nothing is trashed until Nick presses Keep in the inbox. Keep writes horse_stats.csv (a non-blank recorded value wins over the screen read), marks the parents' open mating `foal` for a new horse, and trashes the original only if the shot has no flags. Genes exports are imported one file at a time, not by re-running the full import.

**Reasoning:** Nick chose to confirm each screenshot import (2026-12-08). Stats are fixed at birth, so a recorded value that differs from a new read is more likely a misread; the card shows both. One-file imports keep unrelated files (e.g. an unsupported bee export) from re-reporting errors on every change. The trash rule (unflagged only) is unchanged.

---

## 2026-12-09 — Fit archive compares decoded JSON

**Decision:** The fit archive rewrites a file only when its decoded JSON differs.

**Reasoning:** OTP 26+ orders small atom-keyed maps by atom index, which varies between runs, so equal content encoded to different text and every import rewrote the files.

---
## 2026-12-09 — 6c: strip is a separate page; the shell navigates between modes

**Decision:** The collapsed strip is its own LiveView (`/strip`). The Tauri shell resizes the window and navigates to `/strip` on collapse, and back to the remembered page on expand. Pages call shell commands through `window.__TAURI__`, granted to the localhost origin by an explicit capability.

**Reasoning:** A separate page keeps the normal pages unchanged and usable in a browser, and avoids putting strip data in every page's assigns. Granting the commands explicitly to the remote origin avoids depending on default command access for remote URLs.

---
## 2026-12-09 — 6d: release bundled as a resource, started by the shell; shared database

**Decision:** The packaged app bundles a prod `mix release` (with ERTS) as a Tauri resource and starts/stops it from Rust, instead of a Tauri `externalBin` sidecar. The release uses the same SQLite file as the dev mix tasks, listens on 127.0.0.1 only, and reuses an already-running server on port 4000.

**Reasoning:** `externalBin` expects a single executable, and a release is a directory (a single-binary wrapper like Burrito adds a dependency for no gain here). Sharing the database keeps the app and `mix gorgon.*` consistent; the CSVs remain the source of truth either way. Reusing a running server lets Nick keep using `mix phx.server` without a port clash.

---
## 2026-12-09 — Strip a quarter down the screen; same-result mating updates

**Decision:** The collapsed strip's top edge now sits 25% of the way down the work area (`STRIP_TOP` in app/src-tauri/src/lib.rs) instead of being centred. `gorgon.mating` now updates an open row when the same result is recorded again (pending → pending, pregnant → pregnant), so start times and notes can be filled in later.

**Reasoning:** Nick asked for the strip higher. Re-recording `pregnant` to add a worked-back `started_at` previously appended a duplicate row, because only forward moves (pending → pregnant → foal) counted as updates.

---
## 2026-12-09 — Gene hunting (6e) reuses the stable evaluation

**Decision:** A wild candidate is judged by adding it to the active horses and running the existing `Stable.evaluate` / `Stable.release` (gain = its loss there; missing alleles = its unique ones). Entries Nick makes (sex, breed, headgear, decision) go to a new `docs/data/wild_horses.csv` keyed by the export's hash prefix; the Wild tab finds candidates by their export file name so captured ones stay listed.

**Reasoning:** One measure for "worth a slot" across Stable and Wild keeps verdicts comparable, and it is fast (~0.15 s) so no cache is needed. A CSV keeps the source of truth in docs/data like the other logs; keying by hash survives the rename when a candidate is captured.

---
## 2026-12-10 — Heights after a camera change; re-measure when the reference arrives

**Decision:** A preview flagged `camera_changed` still gets a height (relative to that session's 197 shot, with the camera change noted). After every screenshot import, previews flagged `no_reference_shot` are re-measured if a 197 shot now exists within 3 h (database and screenshots.csv; review state and files untouched).

**Reasoning:** Re-shooting 197 after a camera move is the intended fix, so refusing the height then was too strict (229/230 on 2026-12-10: 197 measured 159 px vs the 167 baseline, foals unchanged between sessions). Re-measuring stored widths needs no new scan, and makes the shot order irrelevant with the live watcher.

---
## 2026-12-10 — Model page: refits are compared live, saved only on Activate

**Decision:** The overlay's Model page refits on the current data each time it loads or data changes (about 0.7 s), shows it beside the active fit, and saves + activates it only when Nick presses Activate refit. Fits saved from the CLI and still inactive are listed with their own Activate buttons. The Now page shows a notice while the refit differs from the active fit.

**Reasoning:** Keeps the rule that only Nick activates fits, without cluttering model_fits (and its git archive) with a saved fit after every new foal. Comparing out-of-sample errors across different horse sets is only indicative, so the page states which set each number comes from.

---
## 2026-12-10 — Release suggestion when matings wait for a slot

**Decision:** The planner also computes the round it would suggest with unlimited stable slots (cap still applied). When that round has more unstarted matings than free slots, the Now page asks `Stable.release` for the difference, protecting horses in open or waiting matings and a config list `keep_horses` (207, per Nick's 2026-12-03 decision), and offers a confirmed Release button that also warns when visuals are missing.

**Reasoning:** The design requires a cull recommendation whenever a foal needs a slot that is not there. Reusing the Stable page's greedy release keeps one definition of "worth a slot". Without the keep list the first pick was 207 (loss 0, weakest best mating), which contradicts Nick's standing decision, so it is protected explicitly rather than by changing the ranking.

---
## 2026-12-11 — Confirmations drawn in the page, not window.confirm

**Decision:** Buttons with `data-confirm` now ask in an in-page `<dialog>` (app.js, capture-phase click listener that runs before phoenix_html) and replay the click on Confirm.

**Reasoning:** The Tauri shell's macOS webview (wry 0.58.2) implements no JavaScript confirm panel, so `window.confirm` returned false at once and every confirmed button (Activate refit, Release…) silently did nothing in the app while working in a browser. An in-page dialog behaves the same in both, with no template changes and no extra Tauri plugin.

---

## 2026-12-11 — Fold-in planner: simulated back-cross with a keep-the-first-carrier rule

**Decision:** The fold-in planner simulates whole genomes generation by generation (200 seeded trials): keep the first foal of a useful sex that carries every folded allele, breed it back to the clarified anchor of the other sex, and stop when a Standardbred carrier reaches 95% of the best recorded score. Recessive alleles get an explicit carrier × carrier step. Each plan is shown twice: today's stable, and with a hypothetical 197-level horse of the sex that lacks one.

**Reasoning:** A closed-form estimate can't follow how the rest of the genome converges to 197 over generations, and simulation stays fast (~0.5 s) because sex and the folded positions are drawn before the full genome. "Useful sex" follows Nick's question about a clarified mare: today only fillies can go back to a clarified partner (197), so most foals are dead ends; the second scenario puts a number on what such a mare would save. The 95% bar (not "beats the best of its sex") keeps the two scenarios comparable.

---

## 2026-12-11 — Shell commands run off the main thread

**Decision:** The Tauri `expand` and `collapse` commands are now `#[tauri::command(async)]`.

**Reasoning:** Clicking the strip made the window vanish, and Nick had to force quit (2026-12-11). The server log shows the expand step navigated normally, and no crash report was written. A plain Tauri command runs on the main thread inside the webview's IPC callback. There it resized the window, turned decorations back on and navigated that same webview. The Ctrl+Option+B shortcut runs the same code outside the callback and works. The cause is a likely explanation, not a confirmed one: it is fixed once a click on the strip expands in the rebuilt app.

**Update (same day):** The rebuilt app still lost the window. With the window lost, it was idle (not hung) and still existed, at x = 2656 on the right-hand external display. On the Retina laptop it belonged at 1328 points. Cause: windows were placed in physical pixels. Growing the strip at the laptop's right edge put most of it on the non-Retina external display. The position was then converted with that display's scale of 1, not 2. Fix: place both modes in logical points, converting each display's work area with its own scale, and move the window before resizing it. Running the commands off the main thread is kept (harmless).

---

## 2026-12-11 — Success base back to 42 after the moon phase changed

**Decision:** Added `{"2026-12-11", 42}` to config `mating_success_base` and recorded the 197 x 02B1 reading (72.75) as a `checked` row in matings.csv.

**Reasoning:** The reading matches the base-42 formula exactly (85 + 38) / 4 + 42, so the 12-09 +10 is gone. Its timing (42 at moon age ~24.8 days, 52 at ~0.3-0.9, 42 at ~2.3) supports Nick's moon hypothesis: a new-moon bonus rather than a lasting change. The base stays a dated config list until the phase boundaries are known; then it could be computed from the moon age.

---

## 2026-12-11 — Longer stallion recovery after a successful mating (hypothesis)

**Decision:** Timers give a stallion `sire_success_recovery_minutes` (282 = 4 h 42 min) after a pregnant/foal mating, and keep the base 2 h 38 min after a failed or still-pending one. Planner and fold-in cadences are unchanged.

**Reasoning:** 227 x 221 (pregnant) showed 227 ready ~2 h 04 min later than the app; Nick's start time was about right, and 197 and mare 220 recovered on time after a failed attempt, which rules out a different base for stallions. One reading only, so it is a config value, not a verified rule.

---

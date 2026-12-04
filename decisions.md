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

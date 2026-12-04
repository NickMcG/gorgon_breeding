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

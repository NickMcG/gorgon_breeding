## 2026-11-30 — Overlay docking and hotkey live in Rust, not the webview

**Decision:** The Tauri window is docked to the right edge of the monitor's work area and the Ctrl+Option+B hotkey is registered in `src-tauri/src/lib.rs`; the window starts hidden and is shown after docking. Toggling re-docks on show.

**Reasoning:** The page is served by Phoenix, so keeping window control in Rust avoids granting the remote page Tauri JS permissions. Using the work area keeps the overlay clear of the menu bar and Dock; starting hidden avoids a flash at the default position.

---

## 2026-11-30 — Spike Reports page polls every 2 s

**Decision:** `ReportsLive` re-lists the Reports folder on a 2 s timer instead of using a file watcher. `OverlaySpike.Reports` is read-only.

**Reasoning:** Good enough to prove the LiveView update path in a throwaway spike; the real watcher is Phase 6. Read-only matches the rule never to modify the game's folder (wild-horse archiving belongs to the Phase 1 importer).

---

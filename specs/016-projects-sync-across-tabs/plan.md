# Implementation Plan: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · **Date** 2026-12-20 · [Specification](spec.md)

## Summary

Each SpecForge tab runs its own Neovim, and every Neovim keeps its own copy of the registry. Today that copy is read only when the dashboard opens and after the dashboard's own actions. `r` does not re-read it, and nothing tells one Neovim that another changed the folder. The judge only judges agents placed in that copy, so a worktree registered in another tab stays unjudged (P14, research R1). Separately, `r` never re-reads Herdr's snapshot, and a background tab shows its last read time as if it were current (P13, research R4, R6).

The design:

- **Registry watch (FR-001c, FR-002, FR-003, FR-013):** `registry.lua` gains `watch(cb)` / `unwatch(id)`: one `uv` fs_event handle on the registry folder per Neovim, with a 1000 ms trailing debounce. If the folder is missing, its parent is watched until it appears. A failure is logged once and the other triggers still work (R2).
- **One refresh path (FR-001, FR-005, FR-006, FR-012):** the dashboard's `refresh_all(kind)` re-reads the registry first. A `registry` refresh (from the watch) reads only added checkouts and drops removed ones. A `full` refresh (`r`, shown again) re-reads every checkout and Herdr. Same-kind requests are coalesced (R5).
- **Shown again (FR-001b, FR-005):** `FocusGained`, `BufEnter` on the dashboard buffer and `TabEnter` call `shown_again()`, with a 10 s cool-down. Herdr 0.9.5 forwards pane focus events (R3). This is checked live at implementation, with a recorded fallback.
- **The judge (FR-004):** no judge change. The inbox judges what the current placement says, and the placement is built from the refreshed registry copy. The background watcher (`watch.lua`) subscribes to the same registry watch (R1, R5).
- **Herdr re-read (FR-006, FR-009, FR-010):** a new `herdr.refresh()` re-subscribes and reads a fresh snapshot when the connection is live, and does nothing otherwise (while uncertain, the back-off reconnect already re-reads). `r` and shown-again call it. A refresh that finds agent states changed with no event in between logs "Herdr events were missed; re-subscribed" (R4).
- **Age marker (FR-007, FR-008):** while a project read fails or is pending, its row shows `observed 17 h ago` instead of the absolute time. While the Herdr line is uncertain or waiting for a re-read, it shows `last read <age>`. Both use the new `SpecForgeStale` group, linked by default to `DiagnosticWarn` (R6).

No spec change was needed at planning.

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | Lua in Neovim 0.10+ (developed on 0.12.2), using `vim.uv` (libuv). |
| **Primary Dependencies** | libuv fs_event (FSEvents on macOS, inotify on Linux). Herdr 0.9.5 socket API: `session.snapshot` and `events.subscribe`, both already used. No new Herdr method. |
| **Storage** | None new. The registry format is unchanged and is only read by the new code. |
| **Testing** | New offline suite `tests/sync.lua` (S1–S8), added to `tests/offline.sh`. Live Q-live-016 and the focus check in `tests/herdr_live.lua`. Existing suites stay green. Dogfooding covers SC-004 and SC-007. |
| **Target Platform** | macOS (primary) and Linux, with Herdr TUI 0.9.5. |
| **Project Type** | A Neovim plugin (`lua/specforge/`). The Herdr TUI plugin package does not change. |
| **Performance Goals** | A registry change reaches every other Neovim in under 5 s (about 1 s debounce plus FSEvents latency). A registry event re-reads only the checkouts that changed. A shown-again refresh runs at most once per 10 s. |
| **Constraints** | No Herdr subprocess, and no connection attempt beyond the existing back-off, while Herdr is absent (001/005). Refreshes only read. One fs_event handle per Neovim. Tests never touch the maintainer's state or Herdr session. |
| **Scale/Scope** | About 80 lines in `registry.lua`, 120 in `dashboard.lua`, 30 in `watch.lua`, 40 in `herdr.lua`, 1 in `ui.lua`, plus a new test suite of about 300 lines. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass | Unchanged. No artifact or derived text changes. |
| II: local-first | Pass | Unchanged. Local file watching only. |
| III: deterministic coordination | Pass, to check | **Pass.** The judge decides on a placement built from the registry as it is on disk, re-read on every trigger. The registry stays the single source of truth; no Neovim keeps a copy that a refresh cannot replace. Coalescing and per-project tokens drop late results (R5). |
| IV: bounded autonomy | Pass | Unchanged. The judge's permissions and lock are untouched. A removed project stops being judged because it loses its placement (FR-004). |
| V: isolation and security | Pass | **Pass.** Only the registry folder (or its parent while it is missing) is watched, inside SpecForge's own state folder. Records are still validated on read. The new tests use isolated `XDG_*` folders, scratch repositories and the fake Herdr server. |
| VI: evidence-based completion | Pass | S1–S8 and Q-live-016 map to FR-001 to FR-013 and SC-001 to SC-006 ([quickstart](quickstart.md)). Dogfooding covers SC-004 and SC-007. At most two reviews. |
| VII: replaceable integrations | **Conditional:** Herdr focus forwarding unverified | **Pass, with one live check.** The Herdr 0.9.5 binary shows per-pane focus reporting (R3). Q4 confirms it live, and a fallback is recorded if it fails. No new Herdr method is used. fs_event is part of Neovim's own libuv, so no dependency is added. |
| VIII: incremental delivery | Pass | Smallest change: one watch, one refresh path, one age helper. It is dogfooded with the maintainer's multi-tab setup. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Contract](contracts/refresh.md) · [Validation guide](quickstart.md)

```text
specs/016-projects-sync-across-tabs/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/refresh.md
├── checklists/requirements.md
└── tasks.md            # /speckit-tasks
```

### Source code (repository root)

```text
lua/specforge/
├── registry.lua    # + watch(cb) / unwatch(id): fs_event, 1000 ms debounce, missing-folder fallback, one-time failure log
├── dashboard.lua   # + refresh_all(kind) with coalescing; r → full; shown_again() on FocusGained/BufEnter/TabEnter (10 s cool-down);
│                   #   registry subscription while open; age_text(); stale marker on project rows and the Herdr line
├── watch.lua       # subscribes to registry.watch while running; rebuilds W.order, drops removed paths, read_all()
├── herdr.lua       # + refresh(): re-subscribe + fresh snapshot when live, else nothing; missed-event warning
└── ui.lua          # + { 'SpecForgeStale', 'DiagnosticWarn' } in STYLES
tests/
├── sync.lua        # new offline suite, S1–S8
├── offline.sh      # runs tests/sync.lua
└── herdr_live.lua  # + Q-live-016 (refresh and re-subscribe), + focus check (Q4) in the Q-live-014 TUI session
README.md           # one paragraph: tabs stay in sync; what `r` re-reads; the stale marker and SpecForgeStale
```

**Structure decision:** the change stays inside the existing modules. The registry module owns the watch because it owns the folder. The dashboard owns the refresh because it owns the view. `herdr.lua` stays the only module that opens Herdr's socket.

## Complexity Tracking

No violations to justify.

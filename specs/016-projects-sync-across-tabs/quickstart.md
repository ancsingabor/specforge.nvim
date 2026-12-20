# Validation Guide: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · [Specification](spec.md) · [Contract](contracts/refresh.md)

## Prerequisites

- Neovim 0.10+ (developed on 0.12.2), Git, macOS or Linux.
- For the live checks: Herdr 0.9.5 (`herdr --version`).
- Never use the maintainer's own state or Herdr session. The suites set every `XDG_*` folder and `HERDR_SOCKET_PATH` to temporary paths.

## Run

```sh
nvim --headless --clean -l tests/sync.lua   # S1–S8
tests/offline.sh                            # every offline suite, network denied, now including sync
tests/herdr_live.sh                         # Q-live-016 and the focus check Q4
```

## Offline cases (`tests/sync.lua`)

Fixture: isolated state folder, two scratch repositories (`alpha`, and `beta` with a linked worktree `beta-002`), the fake Herdr server with one agent pane in `beta-002`. The "other tab" is a child `nvim --headless --clean -l` that calls `registry.add` or `registry.remove` with the same `XDG_STATE_HOME`.

| Case | Steps | Expected | Covers |
| --- | --- | --- | --- |
| S1 | Dashboard open with `alpha`, `beta`. Child registers `beta-002`. Wait up to 5 s. | `beta-002` is in `S.order` and in the tree; its agent is under its feature, not unknown and not outside; the inbox placement for the pane names the project and main checkout; with `beta` in `show` mode and the fake judge, the agent's next turn is judged once. | FR-001c, FR-003, FR-004, SC-001, SC-002 |
| S2 | Child removes `beta-002`. Wait up to 5 s, then give the agent a new turn. | `beta-002` is gone from `S.order`, `S.projects` and the tree; no placement names it; the fake judge gets no new call. | FR-003, FR-004, SC-003 |
| S3 | Child registers three checkouts within 300 ms. | One `registry.list()` call per burst (counted with a spy); the final state lists all three. | FR-002 |
| S4 | Turn off the watch (stub `new_fs_event` to fail). Child registers a checkout. Press `r`. | One log entry about the watch failure; after `r` the checkout is listed; Herdr was re-read (`session.snapshot` request seen by the fake server). | FR-001a, FR-006, FR-013 |
| S5 | Fire `FocusGained` with the dashboard visible; fire it again after 1 s. | The first runs a full refresh (registry, every project, one snapshot request); the second is skipped (cool-down). `BufEnter` and `TabEnter` behave the same. | FR-001b, FR-005, FR-012 |
| S6 | Make a project read fail (remove its folder's read permission) and set its last observation to 17 h ago; refresh. | The row shows `observed 17 h ago` with `SpecForgeStale`, not an absolute time. After the read succeeds again, the absolute time returns. Herdr line: make the fake server drop the stream, check `last read <age>` in `SpecForgeStale`. | FR-007, SC-004 |
| S7 | Herdr absent (no socket). Fire `r`, `FocusGained`, and a registry change. Repeat with the connection `uncertain` (the fake server drops the stream, then stops). | No subprocess named `herdr` is started (spy on `vim.system`/`jobstart`), and no connection attempt besides the back-off timer's, in both states. | FR-010, SC-006 |
| S8 | Change an agent's state in the fake server without sending an event; press `r`. | Counts match the fake server's state after `r`; the log contains "Herdr events were missed; re-subscribed"; a new `events.subscribe` was sent. | FR-009, SC-005 |

Also checked in the suite: `SpecForgeStale` exists with a default link to `DiagnosticWarn`, and a user definition set before opening is kept (FR-008). No file in the registry folder changes during S1–S8 except through the child (FR-011).

## Live checks (`tests/herdr_live.lua`)

- **Q-live-016:** open a connection to the isolated Herdr, start a fake agent, change its state, check the event arrives and the held snapshot updates; then call `herdr.refresh()` and check the held snapshot equals a fresh `session.snapshot` and a new subscription started.
- **Q4 (in the Q-live-014 TUI session):** with a SpecForge tab and a second tab, switch away and back; the SpecForge Neovim records `FocusGained` (an autocommand writes a marker file in the test's temporary folder). If this fails, apply the fallback in research R3 and record it.

## Dogfooding (SC-004, SC-007)

1. Open SpecForge tabs for two projects with `prefix+f`.
2. In tab 1, create and register a feature worktree with an agent. Within 5 s, tab 2 lists it under its feature, and with the project in auto mode the judge acts on the agent's next turn.
3. In tab 2, remove a project. Tab 1 drops it.
4. Leave one tab in the background for over an hour while agents work. Show it again: rows and counts are current, or old data shows its age in the warning style.
5. Check the Messages history for "Herdr events were missed" and record whether it appeared.

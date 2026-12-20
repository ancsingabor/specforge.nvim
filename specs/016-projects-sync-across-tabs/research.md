# Research: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · **Date** 2026-12-20 · [Specification](spec.md) · [Plan](plan.md)

Each item gives the decision, the reason and the alternatives considered. "Code reading" means the current `main` (3439bb5).

## R1. Who reads the registry today, and why the change stays unseen (P14)

**Finding (code reading).** The registry is a folder of one-record files (`stdpath('state')/specforge/projects/<sha256>.json`). Records are written to a temporary file (`.<key>.json.tmp.<pid>.<ns>`) and published by `rename`. Removal is one `unlink` (`lua/specforge/registry.lua`). Three places read it:

| Reader | When it reads | What uses the result |
| --- | --- | --- |
| `dashboard.lua` `reload_membership()` | `M.open()` (a new opening) and `after_action()` (after this dashboard's own action) | `S.members`, `S.order`, so the tree, `agents.build` placement and `_feed_inbox` placement |
| `watch.lua` `M.start()` | Only when the background watcher starts | `W.order`, so the background placement and inbox feed |
| `workspaces.lua` (line 383) | On demand inside actions | Action checks |

`r` calls `M.refresh()`, which re-reads observations and Git for the paths already in `S.order` but never calls `reload_membership()`. The watcher's 60 s timer calls `read_all()`, which also keeps `W.order`. No code is told when another Neovim writes the folder.

The judge has no registry view of its own. `inbox.update(views, placement)` receives the placement built from `S.order` (or `W.order`), and `inbox.lua` takes the judge lock per `placement.main or placement.project` and asks `policy.mode_for(project, main)`. An agent in a checkout missing from `S.order` lands in `outside_views` with no placement, so it is never judged. This is exactly P14.

**Decision.** Keep one registry view per Neovim (`S.order` in the dashboard, `W.order` in the watcher) and make both current. The judge then follows automatically: it judges what the current placement says. No change to `inbox.lua`, `policy.lua` or `judgelock.lua` is needed for FR-004.

**Alternatives.** A separate registry cache shared by the dashboard, watcher and inbox: more moving parts with no benefit, since the inbox already takes its input from the placement.

## R2. How a Neovim learns that the registry folder changed

**Decision.** A `vim.uv.new_fs_event()` handle on the registry folder, owned by `registry.lua` and offered as `registry.watch(cb)` / `registry.unwatch(id)`. One handle per Neovim, started with the first subscriber and closed with the last. Every event restarts a **1000 ms trailing debounce timer**. When it fires, subscribers are called once on the main loop. The subscriber re-reads with `registry.list()` and acts only if the list of paths differs from its view (R5).

**Rationale.**
- libuv's fs_event on a directory uses FSEvents on macOS and inotify on Linux. Both report creates, renames and unlinks of entries. Atomic publication by `rename` means a reader never sees a half-written record; temporary files are already ignored by `list()`. So the edge case "half-written file" cannot occur with SpecForge's own writer, and an invalid record is still skipped as today.
- FSEvents coalesces and may deliver events up to about a second late. A 1000 ms debounce plus that latency stays well under the 5 s target (FR-003). The debounce gives one re-read per burst (FR-002).
- A watch costs no subprocess and no Herdr call (FR-010). Reading the folder is read-only (FR-011).

**Folder not created yet.** `registry.dir()` exists only after the first `add`. Creating it just to watch it would be a write by a read path. Decision: if the folder is missing, watch the nearest existing ancestor (searched up to `/`). On any event, and on `rewatch()`, move the watch to the nearest existing folder whenever that changed, so it walks down to the registry folder as the folders appear, and notify subscribers (Review 1 L2). Showing the tab again and `r` also re-read (FR-001), so even a missed first event heals.

**Failure.** If `new_fs_event` or `start` fails, or the handle reports an error, warn once per Neovim with `vim.notify` at WARN level (a broken watch is something the developer should know about, since tabs then sync only on `r` or when shown again), and keep the other triggers (FR-013; analysis I2). An error after start closes the handle; it is retried on the next `watch()` call or on the next shown-again refresh.

**Alternatives.**
- `fs_poll` every second: a stat loop in every Neovim forever; slower and wasteful.
- A periodic re-read (for example every 10 s): simple, but misses the 5 s target unless frequent, and still needs the shown-again path.
- Notify other Neovims through Herdr (for example workspace metadata): makes the registry depend on Herdr, which may be absent; violates the generic core.
- A socket between Neovims: a new shared service, rejected in the spec's Assumptions.

## R3. Detecting "shown again"

**Finding.** Each SpecForge tab is a Neovim running in a Herdr pane. The Herdr 0.9.5 binary keeps a per-pane `focus_reporting` input state, emits `CSI ?1004h/l`, and contains the error text `failed to forward pane focus event`. So Herdr forwards focus-in and focus-out to panes that ask for it, and Neovim's TUI asks for focus reporting by default. Neovim turns focus-in into `FocusGained`. Inside one Neovim, switching to the dashboard is `BufEnter` / `BufWinEnter` on the dashboard buffer, and switching Neovim tab pages is `TabEnter`.

**Decision.** The dashboard registers, for its lifetime (the same group it already clears on close):
- `FocusGained` (global): refresh if the dashboard is visible in the current tab page;
- `BufEnter` on the dashboard buffer;
- `TabEnter`: refresh if the dashboard is visible in the new tab page.

All three call one function, `shown_again()`, which applies a **10 s cool-down** since the last completed shown-again or `r` refresh, then runs the full refresh (R5). Without the cool-down, moving focus between panes of one Herdr tab would re-read every project on every move.

**To verify at implementation** (quickstart Q4): in an isolated Herdr TUI session, switching Herdr tabs away from and back to a SpecForge tab fires `FocusGained` in its Neovim. If it does not, the plan falls back to the registry watcher plus a 60 s periodic refresh while the dashboard is open (the watcher's existing interval), and the stale marker covers the gap. This fallback is recorded here so tasks can include it only if Q4 fails.

**Verified at implementation (2026-12-20, Q4).** Herdr 0.9.5 forwards focus-in and focus-out to a pane's Neovim when a TUI client is attached: focusing the SpecForge tab gives `FocusGained`, another tab `FocusLost`, and back `FocusGained`. A headless server with no client forwards nothing, so Q4 attaches a client on a pty (`jobstart` with `pty = true`) and sends it the terminal's focus-in. In real use a client is always attached, so the fallback (a 60 s periodic refresh) is not needed and was not built.

**Alternatives.** A periodic refresh only: does not meet "shown again" quickly, and reads projects all night for nothing. `CursorHold`: fires only after input.

## R4. Why agent counts can stay wrong, and the fix (FR-009, P13)

**Findings (code reading).**
1. **`r` never re-reads Herdr.** `M.refresh()` re-reads observations and Git, then `rebuild_agents()` runs on the snapshot already held (`S.herdr.snapshot`). Only `after_action()` calls `herdr.resync()`. So if the held snapshot is old, `r` redraws old agent states. This alone explains "counts stay wrong after `r`" in the playground report.
2. **A snapshot is re-read only on an event.** `herdr.lua` re-reads `session.snapshot` when the event stream delivers a line (`schedule_read`), or after a reconnect. Agent status events are subscribed per pane ID (`pane.agent_status_changed` with `pane_id`), refreshed when a read sees a new pane list. If the stream stops delivering without closing (no EOF, no error), nothing notices: there is no heartbeat, and the state stays `live`. A background Neovim that missed events keeps an old snapshot indefinitely.
3. Which of the two happened overnight in P13 cannot be reconstructed from the log. Finding 1 is certain. Finding 2 is a gap that Herdr's interface allows (a silent stream cannot be told apart from a quiet session).

**Decision.**
- **`herdr.refresh()`** (new, read-only): only when the state is `live`, it forces a new event subscription (`c.ids = nil`, then the normal `open_sub` → `read` path), so one fresh `session.snapshot` is read once the new stream has started. The new stream replaces the old one only after it starts, as today. In every other state (`connecting`, `uncertain`, `unavailable`, `incompatible`, or no connection) it does nothing. `uncertain` means the stream was just lost and Herdr may be gone: the back-off timer is already reconnecting (with the version-checking `ping`) and re-reads when it succeeds, so an extra attempt there would break FR-010 (analysis I1).
- `r` and `shown_again()` call `herdr.refresh()`. `after_action()` keeps `resync()`.
- **Missed-event check.** `refresh()` remembers the held snapshot and the time of the last stream line, and passes that check only to the `read` it starts itself (through the `open_sub` callback), never to an event-driven read that runs at the same time (analysis A1). While an event-driven read is due or running, the refresh makes no check, because that read already carries the change the event announced (Review 1 L1). When that read returns agent states that differ from the held ones, and no stream line arrived in between, `herdr.lua` warns once, `"Herdr events were missed; re-subscribed"`, so dogfooding shows whether finding 2 happens in practice.
- **Live probe Q-live-016** (`tests/herdr_live.lua`): with the isolated Herdr, hold a subscription open, change an agent's state, and check that the event arrives and that `herdr.refresh()` leaves the held snapshot equal to a fresh read. This tests the boundary; it cannot reproduce an overnight stall.

**Alternatives.** A periodic snapshot read as a heartbeat: costs a socket round-trip every few seconds in every Neovim, forever; the shown-again refresh already covers the user-visible case. Reconnecting on every `FocusGained`: the cool-down plus `refresh()` does this at a bounded rate.

## R5. The full refresh and coalescing (FR-005, FR-006, FR-012)

**Decision.** One function in the dashboard, `refresh_all(reason)`, used by `r`, `shown_again()` and the registry watcher:

1. `reload_membership()` (re-read the registry).
2. If the trigger is the registry watcher: refresh only checkouts that were added (observation and Git), drop removed ones, and rebuild agents. Unchanged checkouts are not re-read; the watcher fires for every register in any tab and should stay cheap.
3. If the trigger is `r` or shown-again: `M.refresh()` for every checkout, and `herdr.refresh()`.
4. `rebuild_agents()` runs as today after reads, which feeds the inbox and so the judge.

**Coalescing.** A refresh of a kind (`registry`, `full`) that is asked for while one of the same kind is running sets a `again` flag; when the running one finishes, one more runs. A `full` refresh covers a pending `registry` one. Per-project reads already use tokens (`p.token`) so a late result of an older read is dropped.

**Background watcher.** `watch.lua` subscribes to `registry.watch()` while running. On a change it rebuilds `W.order` from `registry.list()`, drops `W.obs`/`W.repos` of removed paths and calls `read_all()`. This keeps the judge current in a Neovim whose dashboard is closed (rare in the Herdr plugin, where the dashboard is always open, but the same rule).

**Alternatives.** Re-reading everything on every registry event: simpler, but each register in one tab would make every other Neovim re-read every project and run Git for each.

## R6. Showing age instead of a time that looks current (FR-007, FR-008)

**Finding (code reading).** `project_status()` shows `observed <YYYY-MM-DD HH:MM:SS>`, plus `OUTDATED — <error>` on a failed read or `refreshing…` while a read runs. The Herdr line shows status words, not a time; the connection keeps `confirmed_at` (`os.time()` of the last good snapshot) but the dashboard never shows it.

**Decision.**
- A helper `age_text(t)` returns `"just now"` under 60 s, then `"N min ago"`, `"N h ago"` (under 48 h) and `"N d ago"`. It uses `os.time()`, wall-clock seconds, so time spent asleep is counted (edge case "computer slept").
- **Project rows:** when `p.refreshing` or `p.error` and `p.obs` exists, the text becomes `observed <age>` drawn with `SpecForgeStale`, instead of the absolute time. Otherwise the absolute time stays as today.
- **Herdr line:** when the status is `uncertain`, or `live` with `S.stale` (a re-read pending), and `confirmed_at` is known, append `· last read <age>` drawn with `SpecForgeStale`.
- `SpecForgeStale` joins `ui.STYLES` with a default link to `DiagnosticWarn`, so it is defined with `default = true` and is overridable like the other groups (FR-008). Slice D picks the final colour.

**Alternatives.** Always show the age: changes every row for the fresh case, which the spec leaves alone. A separate stale banner: less precise about which data is old.

## R7. Tests

**Decision.**
- **New offline suite `tests/sync.lua`** (headless, isolated state folders, scratch Git repositories, the fake Herdr server of `tests/support.lua`), added to `tests/offline.sh`. Cases S1–S8 in [quickstart.md](quickstart.md). The "other tab" is a child `nvim --headless --clean -l` that calls `registry.add` / `registry.remove` with the same `XDG_STATE_HOME`, so the change really comes from another process.
- **`tests/herdr_live.lua`**: Q-live-016 (R4) and, in Q-live-014's TUI session, the `FocusGained` check of R3 (Q4).
- **Dogfooding** for SC-004 (a tab in the background for over an hour) and SC-007.

Existing suites must stay green: `agents`, `workspaces`, `inbox`, `waiting` open the dashboard and may see the new autocommands and watcher; `_reset()` closes the watcher.

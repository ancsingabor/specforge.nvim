---
description: "Task list for 016: projects stay in sync across tabs"
---

# Tasks: Projects Stay in Sync Across Tabs

**Input**: Design documents from `specs/016-projects-sync-across-tabs/`: [plan](plan.md), [spec](spec.md), [research](research.md), [data model](data-model.md), [contract](contracts/refresh.md), [validation guide](quickstart.md).

**Tests**: the new offline suite `tests/sync.lua` (cases S1–S8 of quickstart.md) and Q-live-016 / Q4 in `tests/herdr_live.lua` are the boundary checks Constitution VI and VIII require (research R7). Each story's cases are written in that story's phase, after its code. Existing suites (`agents`, `workspaces`, `inbox`, `waiting`, `observer`, `reader`, `usage`) must stay green.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no unfinished dependency).
- **[Story]**: US1 to US3, as in spec.md.

---

## Phase 1: Setup

- [X] T001 Create `tests/sync.lua`, modelled on the head of `tests/agents.lua`: a header comment (Feature 016, cases S1–S8 of `specs/016-projects-sync-across-tabs/quickstart.md`, run with `nvim --headless --clean -l tests/sync.lua`, the real Herdr and the maintainer's state are never reached); isolated `XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` under a short `/tmp/sfs-XXXXXX` folder set **before** any SpecForge module loads; then `local T = dofile(ROOT .. '/tests/support.lua')`. End with a summary line and a nonzero exit on any failed assertion, as the other suites do. Leave a placeholder `-- cases` section.
- [X] T002 In `tests/offline.sh`, add `sandbox-exec -p "$profile" nvim --headless --clean -l tests/sync.lua || status=$?` after the `usage` line, and add Feature 016 (sync) to the header comment's list of suites.

---

## Phase 2: Foundational (shared by every story)

**⚠️** US1–US3 all depend on this phase.

- [X] T003 [P] In `lua/specforge/ui.lua`, add `{ 'SpecForgeStale', 'DiagnosticWarn' }` to `M.STYLES` (after `SpecForgeAgentText`) and `M.STALE = 'SpecForgeStale'` next to `M.DIM`. It is then defined by the existing `define()` with `{ link = 'DiagnosticWarn', default = true }`, so a user or colour-scheme definition wins (FR-008). Add a one-line comment: "Feature 016: old data's age marker; slice D picks the colour."
- [X] T004 [P] In `lua/specforge/herdr.lua`, add `M.refresh()` after `M.resync()` (contracts/refresh.md, "herdr.refresh()"; research R4):
  - If `C` is nil or `C.status ~= 'live'`, return without doing anything. In particular, do nothing while `'uncertain'`: the stream was just lost, Herdr may be gone, and the back-off timer is already reconnecting through `ping` and re-reads on success. An extra attempt there would break FR-010 (analysis I1).
  - Otherwise set `C.ids = nil` and call `open_sub(C, pane_ids(C.snapshot), function() read(C, check) end)`, where `check = { snapshot = C.snapshot, last_event = C.last_event, epoch = C.epoch }`. A fresh stream replaces the old one once it starts, then a fresh `session.snapshot` is read.
  - In the subscription's `on_line` callback inside `open_sub`, set `c.last_event = uv.now()` before `schedule_read(c)`. Add `last_event` to the connection record (data-model.md, "Herdr connection").
  - Missed-event check (analysis A1): give `read(c, check)` an optional second parameter. Only the `refresh()` callback passes it; event-driven reads (`schedule_read`), reconnect reads and `fresh_snapshot` never do. If `read` is busy (`c.reading`), keep `check` in `c.again_check` and pass it to the follow-up read that `c.again` triggers. After a successful, validated read with a `check` whose `epoch` equals `c.epoch`, compare `agent_states(check.snapshot)` with `agent_states(res.snapshot)`, where `agent_states(s)` maps each `agents[].pane_id` to its `status` (and `completion_seq` when present). If they differ and `c.last_event == check.last_event`, call `vim.notify('Herdr events were missed; re-subscribed', vim.log.levels.WARN, { title = 'SpecForge' })`. `lost()` and `M.stop()` drop any kept check.
  - Update the module's header comment: Feature 016 adds no method; `refresh()` re-subscribes and re-reads with the existing `events.subscribe` and `session.snapshot`.
- [X] T005 In `lua/specforge/dashboard.lua`, add the refresh request state and `refresh_all(kind, on_done)` (data-model.md, "Refresh request"; research R5), placed after `reload_membership()`:
  - State in `S`: `refresh_running` (nil | `'registry'` | `'full'`), `refresh_again` (nil | kind), `last_full` (number, `uv.now()` of the last finished `full`). Reset them in `M._reset()` and on `M.open()`.
  - `kind == 'full'`: `reload_membership()`, then `M.refresh(cb)` (every checkout, observation and Git), then `herdr.refresh()`. Set `S.last_full = vim.uv.now()` when the refresh's callback runs.
  - `kind == 'registry'`: compute the change set against the view before re-reading (`added` = in the new `registry.list()` but not in `S.members`; `removed` = in `S.members` but not in the new list). If both are empty, finish at once. Otherwise `reload_membership()` (which already drops `S.projects` of removed paths); also drop `S.repos[path]`, `S.expanded['p:' .. path]` and `S.layout[path]` for removed paths; call `refresh_one(path, step)` for each added path; when all added are done (or at once when none were added), `render()` and `rebuild_agents()`. Do not call `herdr.refresh()`.
  - Coalescing (FR-012): if `S.refresh_running` is set, set `S.refresh_again` to the stronger of `S.refresh_again` and `kind` (`full` > `registry`), call `on_done` when that later run finishes, and return. When a run finishes, clear `S.refresh_running`; if `S.refresh_again` is set, clear it and run that kind once. Guard every callback with `S.session` so a closed or reopened dashboard drops late results.
  - Expose it as `M._refresh_all` for tests.

**Checkpoint**: all existing offline suites still pass (`sh tests/offline.sh`); nothing calls `refresh_all` yet.

---

## Phase 3: User Story 1 — Registry changes reach every tab and the judge (P1) 🎯 MVP

**Goal**: a register or remove in any Neovim reaches every other dashboard, and so the judge, within 5 s.

**Independent test**: S1, S2, S3 and the watch-failure part of S4 (quickstart.md).

- [X] T006 [US1] In `lua/specforge/registry.lua`, add the registry watch (contracts/refresh.md, "registry.watch"; data-model.md, "Registry watch"; research R2):
  - Module state `Wt = { handle = nil, target = nil, subs = {}, next_id = 0, timer = nil, failed_logged = false }` and `M.DEBOUNCE_MS = 1000`.
  - `local function watch_target()`: the first existing directory among `M.dir()`, `vim.fs.dirname(M.dir())` (`stdpath('state')/specforge`) and `vim.fn.stdpath('state')`, checked with `uv.fs_stat(...).type == 'directory'`. Never create a folder (FR-011).
  - `local function fire()`: call every callback in `Wt.subs` with `pcall`, on the main loop.
  - `local function on_event(err)`: if `err`, call `fail(err)` and return. Otherwise, if `Wt.target ~= M.dir()` and `M.dir()` now exists, restart the handle on `M.dir()`. Then (re)start `Wt.timer` for `M.DEBOUNCE_MS` (stop it first if running), and on expiry `vim.schedule(fire)`.
  - `local function start()`: create `uv.new_fs_event()`, `start(target, {}, on_event)`; on any failure call `fail(reason)` and return `nil, reason`.
  - `local function fail(reason)`: close the handle (if not closing) and the timer, set `Wt.handle = nil`; the first time only, `vim.notify('SpecForge could not watch the project registry (' .. tostring(reason) .. '); r and showing the dashboard still refresh it', vim.log.levels.WARN, { title = 'SpecForge' })` and set `Wt.failed_logged = true` (FR-013: warn once per Neovim, at WARN level as research R2 decides; analysis I2).
  - `M.watch(cb)`: add `cb` under a new id; if there is no handle, `start()`. Return the id (also when starting failed, so the subscription survives a later `rewatch`), plus the error as a second value if it failed.
  - `M.unwatch(id)`: remove the subscription; when none remain, close the handle and the timer and reset `Wt.target`.
  - `M.rewatch()`: if there are subscriptions and no handle, `start()` again.
  - `M._watch_state = Wt` for tests. Update the module's header comment to name Feature 016.
- [X] T007 [US1] In `lua/specforge/dashboard.lua`, subscribe the dashboard to the watch: in `M.open()`, after `reload_membership()`, set `S.registry_watch = registry.watch(function() if is_open() then refresh_all('registry') end end)`; in the code that closes the dashboard (the `BufWipeout` handler and `M.close()`, wherever `stop_herdr()` runs) and in `M._reset()`, call `registry.unwatch(S.registry_watch)` and clear it. Do not subscribe twice when `M.open()` only focuses an open dashboard.
- [X] T008 [P] [US1] In `lua/specforge/watch.lua`, subscribe the background watcher: in `M.start()`, after `read_all()`, set `W.registry_watch = registry.watch(on_registry_change)`; in `M.stop()`, `registry.unwatch(W.registry_watch)` and clear it. `on_registry_change()`: return unless `W.running`; rebuild `W.order` from `registry.list()` (sorted), delete `W.obs[path]` and `W.repos[path]` for paths no longer listed, then `read_all()` (which feeds the inbox, and so the judge, when it finishes). Add Feature 016 to the header comment ("it also re-reads the registry when the folder changes").
- [X] T009 [US1] In `tests/sync.lua`, add the fixture and cases S1–S3 (quickstart.md):
  - Fixture: scratch Git repositories `alpha` and `beta` with a linked worktree `beta-002` (on branch `002-weekly`, with `specs/002-weekly/spec.md`), registered `alpha` and `beta` with `registry.add`; the fake Herdr server from `T` with one agent pane whose cwd is `beta-002`. Helper `other_tab(lua_snippet)`: runs `vim.system({ 'nvim', '--headless', '--clean', '-l', script }, { env = <same XDG_* and an unset HERDR_SOCKET_PATH> }):wait()` where `script` adds the repo root to `runtimepath` and runs the snippet (for example `require('specforge.registry').add(path)`). Set `registry.DEBOUNCE_MS` unchanged (1000).
  - Judge setup (analysis G1), as `tests/waiting.lua` does it: `package.path = ROOT .. '/?.lua;' .. package.path`, `local FJ = require('tests.fixtures.fake_judge')`, `FJ.reset()`, and `vim.g.specforge.judge = { projects = { [beta] = { mode = 'show', judge = 'tests.fixtures.fake_judge' } } }`. `show` mode judges but never replies. The `beta-002` agent's screen ends with a question line (`Proceed with the plan?`), as the fake judge's default expects.
  - **S1**: open the dashboard; `other_tab` registers `beta-002`; `wait_until` (5000 ms) that `S.members[beta_002]`, that the agent is in `S.agents.by_feature[beta_002]['002-weekly']`, not in `unknown` or `outside_views`, and that the inbox item for the pane has `workspace == beta_002` and `main == beta`. Then give the agent a new turn in the fake server (status `working` → `idle` with a new `completion_seq`, with its event) and `wait_until` (5000 ms) `#FJ.calls == 1`, with the call's input naming the pane (FR-003, FR-004, SC-001, SC-002).
  - **S2**: `other_tab` removes `beta-002`; within 5000 ms `S.members[beta_002]` and `S.projects[beta_002]` are nil, no rendered line names `beta-002`, and the inbox holds no placement for it. Note `#FJ.calls`, give the agent another new turn, wait 2000 ms, and check `#FJ.calls` is unchanged (FR-003, FR-004, SC-003).
  - **S3**: wrap `registry.list` in a counting spy; `other_tab` registers three new scratch checkouts in one child run; after the watch settles (wait 2500 ms), the spy counted exactly one call from `refresh_all('registry')` for the burst, and all three are in `S.order` (FR-002).
  - Also check that the background watcher follows: close the dashboard (`watch.start()` runs), register a checkout from `other_tab`, and within 5000 ms `require('specforge.watch')._state.order` contains it.

**Checkpoint**: S1–S3 pass. US1 is usable on its own: tabs and the judge stay in sync on registry changes.

---

## Phase 4: User Story 2 — A tab shown again is current, or says how old it is (P1)

**Goal**: showing a dashboard again refreshes everything; data that is old shows its age.

**Independent test**: S5, S6, S7 (quickstart.md), and Q4 live.

- [X] T010 [US2] In `lua/specforge/dashboard.lua`, add `M.SHOWN_COOLDOWN_MS = 10000` and `local function shown_again()`: return unless `is_open()` and the dashboard buffer is shown in a window of the current tab page (`vim.fn.win_findbuf(S.buf)` intersected with `vim.api.nvim_tabpage_list_wins(0)`); return if `S.last_full` and `vim.uv.now() - S.last_full < M.SHOWN_COOLDOWN_MS`; otherwise `registry.rewatch()` and `refresh_all('full')`. Expose it as `M._shown_again`.
- [X] T011 [US2] In `lua/specforge/dashboard.lua`, register the shown-again autocommands where the dashboard's other buffer autocommands are created (`create_buffer()`, near the `BufWipeout` handler), in an augroup `SpecForgeDashboardShown` created with `clear = true` and deleted when the buffer is wiped: `FocusGained` (global) → `shown_again()`; `BufEnter` with `buffer = buf` → `shown_again()`; `TabEnter` (global) → `shown_again()`. Each callback is wrapped in `vim.schedule` so it runs after the window change settles.
- [X] T012 [US2] In `lua/specforge/dashboard.lua`, add `local function age_text(t)` after `fmt_time` (data-model.md, "Data age"): with `d = os.time() - t`, return `'just now'` when `d < 60`, `math.floor(d / 60) .. ' min ago'` when `d < 3600`, `math.floor(d / 3600) .. ' h ago'` when `d < 48 * 3600`, else `math.floor(d / 86400) .. ' d ago'`. Expose it as `M._age_text`.
- [X] T013 [US2] In `lua/specforge/dashboard.lua`, show the stale marker (FR-007; research R6):
  - **Project rows (analysis U1):** change `project_status(p)` to return `text, stale_from, stale_to`. When `p.obs` exists and (`p.refreshing` or `p.error`), the `observed` part is `'observed ' .. age_text(p.obs.time)` instead of `'observed ' .. fmt_time(p.obs.time)`, and `stale_from`/`stale_to` are its 0-based byte start and end within `text`; otherwise both are nil. Keep the `OUTDATED — <error>` and `refreshing…` parts as they are. Update its three callers in `lua/specforge/dashboard.lua` (today at lines 863, 881 and 907; find them with `grep -n 'project_status(' lua/specforge/dashboard.lua`): in each, the status is the last part of the row text before `with_rollup` appends the agent counts, so `prefix = #row_text_before_rollup - #status`. When `stale_from` is set, append `{ prefix + stale_from, prefix + stale_to, ui.STALE }` to the marks list that `with_rollup` returns (`tmarks` / `wmarks`) before passing it to `add()`. That is the `{ from, to, group }` triple `add()` already takes (`lua/specforge/dashboard.lua` around line 633). Line 881's fallback string (`main checkout not registered …`) gets no mark.
  - **Herdr line:** in `herdr_line_marks()`, when `S.herdr` has `confirmed_at` and (`S.herdr.status == 'uncertain'` or (`S.herdr.status == 'live'` and `S.stale`)), append `' · last read ' .. age_text(S.herdr.confirmed_at)` and a mark for it with `ui.STALE`.
  - Fresh data keeps today's display exactly.
- [X] T014 [US2] In `tests/sync.lua`, add cases S5–S7 (quickstart.md):
  - **S5**: with the dashboard visible, spy on `refresh_all` (or count the fake server's `session.snapshot` requests and `observer.read_project` calls); `vim.api.nvim_exec_autocmds('FocusGained', {})` → one full refresh (registry re-read, every checkout read, one snapshot request). Fire it again after 1 s → no refresh (cool-down). Set `S.last_full` 11 s back and fire `BufEnter` on the dashboard buffer, then do the same with a `:tabnew` / `:tabprevious` round trip for `TabEnter` → one refresh each. Fire `FocusGained` while the dashboard is not shown in the current tab page → no refresh (FR-001b, FR-005, FR-012).
  - **S6**: set `S.projects[alpha].obs.time = os.time() - 17 * 3600` and make its next read fail (stub `observer.read_project` for that path to return `{ ok = false, error = 'test failure' }`); run a full refresh; the row's text contains `observed 17 h ago` and the extmark at that range uses `SpecForgeStale`; no `%d%d%d%d%-%d%d%-%d%d` date appears in that row. Restore the stub, refresh again: the absolute time is back. For the Herdr line, make the fake server drop the event stream (status becomes `uncertain`) with `confirmed_at` set 3 min back: the line contains `last read 3 min ago` with `SpecForgeStale`. Check `SpecForgeStale` links to `DiagnosticWarn`, and that a definition set with `nvim_set_hl` before `ui` defines its groups is kept (FR-007, FR-008, SC-004).
  - **S7**: stop the fake server and remove its socket; spy on `vim.system` and `vim.fn.jobstart` and on `herdr.request` and `herdr.subscribe`; press `r` (`M._refresh_all('full')`), fire `FocusGained` (cool-down reset), and register a checkout from `other_tab`; no spawned command's first argument is `herdr`, and `herdr.request` / `herdr.subscribe` were called only by the existing back-off timer (no call from `herdr.refresh()`). Repeat with the connection `uncertain`: restart the fake server, wait for `live`, make it drop the event stream and stop, check `herdr.status() == 'uncertain'`, then press `r` and fire `FocusGained` again: again no call outside the back-off timer (FR-010, SC-006; analysis I1).
- [X] T015 [US2] In `tests/herdr_live.lua`, inside the Q-live-014 TUI session, add check **Q4**: start the SpecForge tab's Neovim with an extra `--cmd` that registers `autocmd FocusGained * call writefile(['focus'], '<LIVE_TMP>/focus-marker', 'a')`; create a second tab, focus it, focus the SpecForge tab again, and wait (5 s) for the marker file. On success write `herdr_live: Q4 focus ok`. On failure, fail the check with a message pointing to research R3's fallback. Name Q4 in the header comments of `tests/herdr_live.lua` and `tests/herdr_live.sh`.

**Checkpoint**: S5–S7 and Q4 pass (Q4 passed with a TUI client attached; no fallback needed, see research R3). If Q4 fails, add a task for research R3's fallback (a 60 s periodic `refresh_all('full')` while the dashboard is open) before going on, and record it in research.md.

---

## Phase 5: User Story 3 — `r` re-reads everything (P2)

**Goal**: `r` re-reads the registry, every project and Herdr; counts match Herdr afterwards.

**Independent test**: S4, S8 (quickstart.md), and Q-live-016.

- [X] T016 [US3] In `lua/specforge/dashboard.lua`, change the `r` mapping (`map('r', function() M.refresh() end, 'Refresh registered projects')`) to `map('r', function() refresh_all('full') end, 'Refresh the registry, projects and Herdr')`, and call `registry.rewatch()` first. `r` has no cool-down (FR-006). Update the help text or README key list wherever `r`'s description appears (`grep -n "Refresh registered projects"` across `lua/` and `README.md`).
- [X] T017 [US3] In `tests/sync.lua`, add cases S4 and S8 (quickstart.md):
  - **S4**: stub `vim.uv.new_fs_event` to return nil (restore afterwards), reset the watch (`registry._watch_state`), reopen the dashboard; check exactly one WARN notification about watching the registry (capture `vim.notify`); `other_tab` registers a checkout; after 2500 ms it is **not** listed; press `r`; it is listed, and the fake server saw a new `session.snapshot` request (FR-001a, FR-006, FR-013).
  - **S8**: change an agent's status in the fake server's state **without** sending an event; press `r`; `wait_until` the dashboard's counts match the fake server's state; the captured notifications include `Herdr events were missed; re-subscribed`; the fake server received a new `events.subscribe` (FR-009, SC-005).
- [X] T018 [P] [US3] In `tests/herdr_live.lua`, add **Q-live-016** after Q-live-005's observer checks (it needs only the headless server and a fake agent, not the TUI): start `herdr.start(on_change)` against the isolated server, start a fake agent (`tests/fixtures/fake_agent.sh`), change its state, check the event arrives and `on_change` gets a snapshot with the new state; then call `herdr.refresh()` and check that a new subscription started (the connection's `sub` handle changed) and the held snapshot's agents equal a fresh `herdr.request('session.snapshot')` result. Write `herdr_live: Q-live-016 ok`, and name Q-live-016 in the header comments of `tests/herdr_live.lua` and `tests/herdr_live.sh`.

**Checkpoint**: S4, S8 and Q-live-016 pass.

---

## Phase 6: Polish and cross-cutting

- [X] T019 [P] In `README.md`, add one short paragraph in the dashboard section: open SpecForge tabs stay in sync when a project or worktree is registered or removed in any of them; showing a tab again and `r` re-read the registry, the projects and Herdr; old data shows its age (`observed 17 h ago`) in the `SpecForgeStale` highlight group, which links to `DiagnosticWarn` by default.
- [X] T020 Run `sh tests/offline.sh` (every offline suite including `sync`) and `sh tests/herdr_live.sh`; fix any failure in the existing suites caused by the new autocommands, the watch or `refresh_all` (for example a suite that does not call `dashboard._reset()` and leaves a watch open). All suites pass.
- [ ] T021 (steps 0–3 done; step 4 deferred by the maintainer) Dogfood (quickstart.md, "Dogfooding"; SC-004, SC-007): install the branch, open two SpecForge tabs with `prefix+f`, register a worktree with an agent in one tab and confirm the other lists it and the judge acts in auto mode; remove a project in the other tab; leave one tab in the background for over an hour and show it again. Record the result, and whether "Herdr events were missed" appeared, in `specs/016-projects-sync-across-tabs/verification.md` for Review 1.

---

## Dependencies

- **Phase 1 → Phase 2 → stories.** T003 and T004 are independent; T005 needs neither.
- **US1 (Phase 3)** needs T005. T006 before T007 and T008; T008 can run beside T007. T009 after T006–T008.
- **US2 (Phase 4)** needs T003, T004, T005. It does not need US1, except that `shown_again()` calls `registry.rewatch()` (T006). If US2 is built before US1, make that call conditional.
- **US3 (Phase 5)** needs T004 and T005. T018 depends only on T004.
- **Polish** after the stories it documents or tests.

Story order by value: US1 (MVP, P14), then US2 (P13), then US3.

## Parallel examples

- Phase 2: T003 (`ui.lua`) and T004 (`herdr.lua`) together, then T005 (`dashboard.lua`).
- US1: T008 (`watch.lua`) beside T007 (`dashboard.lua`), both after T006.
- US3: T018 (`tests/herdr_live.lua`) beside T016/T017.
- Polish: T019 (`README.md`) beside T020.

## Implementation strategy

1. **MVP:** Phases 1–3. This fixes P14: registry changes reach every tab and the judge. Check S1–S3, then try it with two real tabs.
2. **Add US2:** the shown-again refresh and the age marker fix P13. Check Q4 early (T015). It decides whether the fallback is needed.
3. **Add US3:** `r` re-reads Herdr, and the missed-event log gives evidence for the overnight case.
4. **Polish and Review 1.**

# Tasks: Herdr Agent Observer

Implement against [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), the [Herdr contract](contracts/herdr.md), the [dashboard changes](contracts/observer.md) and the [validation guide](quickstart.md). Paths are relative to the repository root. Run with Neovim 0.12.2 on macOS.

**Rules for tests:**
- Never connect to the maintainer's Herdr session in tests. Use the fake server from T001, or the isolated server of `tests/herdr_live.sh`.
- After every task, `nvim --headless --clean -l tests/observer.lua`, `nvim --headless --clean -l tests/reader.lua` and (once T001 exists) `nvim --headless --clean -l tests/agents.lua` must pass, except where a task names the old assertions it replaces.

**Parallel work:** a [P] task may run alongside other [P] tasks of the same phase once its prerequisites are complete.

## Phase 1 — Setup

- [X] T001 [P] Create `tests/agents.lua` with the same runner as `tests/observer.lua`: an isolated `XDG_STATE_HOME`, `test(name, fn)` and `check`, a nonzero exit on failure, and the temporary directory removed at the end.
  - **Fake server:** add `fake_herdr(opts)`, a `vim.uv.new_pipe()` server on `<TMP>/herdr.sock`.
    - It answers each line-delimited JSON request from a script: `ping` → `{type="pong", version=opts.version or "0.9.5", protocol=22}`; `session.snapshot` → `{type="snapshot", snapshot=<current table>}`; `pane.focus` → `{type="ok"}`, or an `error` when the pane is unknown.
    - It closes each connection after the reply. The only exception is `events.subscribe`: that connection replies `{"result":{"type":"subscription_started"}}` and stays open as a stream.
  - **Controls:** `set_snapshot(t)`, `emit(event, data)` (writes `{"event","data"}` to every open stream), `lose_events()` (writes `{"id":…,"error":{"code":"events_lost",…}}`, then closes the streams), `drop_streams()` (EOF), `stop()` and `start()` (the same path, for a restart), `refuse()` (the socket file exists but nothing listens) and `requests` (a log of `{method, params}`).
  - **Helpers:** add `wait_until(pred, ms)`, built on `vim.wait`.
  - **Isolation (constitution V):** at the top of the file, before any `require('specforge.…')`, set `vim.env.HERDR_SOCKET_PATH = TMP .. '/herdr.sock'` (the fake server's path) and `vim.env.HERDR_PANE_ID = nil`, so no case can reach the Herdr session the tests run in. Only A1 sets `HERDR_PANE_ID`, on purpose, and clears it afterwards.
- [X] T002 [P] In `tests/agents.lua`, add fixture helpers.
  - `make_checkout(name, opts)` creates a temporary git repository with the SpecForge layout (`.specify/memory/constitution.md`, plus `specs/003-a/spec.md`, `specs/004-b/spec.md` and `specs/005-c/spec.md`), an initial commit, an optional branch `opts.branch` and an optional `.specify/feature.json` holding `{"feature_directory":"specs/<id>"}`.
  - `make_worktree(main, rel, branch)` creates a linked worktree **inside** the main checkout, for example `<main>/.claude/worktrees/w5` (R8).
  - `register(path)` registers through `require('specforge.registry')`, as `tests/observer.lua` does.
  - `pane(id, ws, opts)` and `snapshot(panes, workspaces)` build snapshot tables with the fields in the [data model](data-model.md#validation-of-herdr-responses).
  - `inventory(path)` returns the file list and bytes, reusing the helper style of `tests/observer.lua`.

## Phase 2 — Foundations (block every user story)

- [X] T003 Create `lua/specforge/agents.lua` with pure functions (no I/O):
  - **`sanitize(s)`:** for a non-string, return `''`. Remove C0 and C1 control characters and ESC sequences. Replace newlines and tabs with spaces. Collapse runs of spaces. Cut to 80 characters, ending in `…` (R10).
  - **`checkout_for(place, checkouts)`:** of the canonical checkout paths that contain `place`, return the one with the **longest** path, or nil (R8).
  - **`place(agent, ctx)`:** apply the FR-002 rule from the data model, where `ctx = { features = {ids}, pane_token, workspace_token, branch, current }`.
    1. **Label:** use the pane token if present, otherwise the workspace token. The label matches when it equals an ID, or is a 3-digit prefix shared by exactly one ID. Then return `{feature, source='label'}`. Otherwise return `{reason='label "<v>" names no feature'}` and **do not** try the next steps.
    2. **Branch:** if the branch matches `^(%d%d%d)$` or `^(%d%d%d)-`, and exactly one ID has that prefix, return `source='branch'`.
    3. **Current feature:** if `current` is `specs/<id>` and `<id>` is in `features`, return `source='current'`.
    4. **Otherwise:** return `{reason = 'no label, branch "<b>" names no feature, no current feature'}`, with `detached HEAD` in place of the branch part when there is no branch.
  - **`views(snapshot, own_pane_id, seen)`:** return one agent view per pane that is in `snapshot.agents` or has a non-null `agent`, skipping `own_pane_id`. Fields:
    - `name` = sanitized `display_agent`, else `agent`, else `agent`.
    - `state` = `agent_status`, or `unknown` when it is outside `idle|working|blocked|done|unknown`.
    - `status_text` = sanitized `state_labels[state]`, or nil.
    - `place` = `foreground_cwd`, else `cwd`.

    Panes in `seen` that are still in `snapshot.panes` but are no longer agents become views with `state='ended'`. The function returns the views and the updated `seen` (R5).
  - **`sort(views)`:** order by state (blocked, working, idle, done, unknown, ended), then by `pane_id`.
- [X] T004 In `tests/agents.lua`, add pure tests for T003:
  - **Placement:** label by full ID, by prefix, and an ambiguous prefix. A workspace token used only when the pane has none. An invalid label that does not fall through to a valid branch. Branch `005-x` and branch `005`. A branch with no matching feature that falls back to the current feature. A detached HEAD. The longest checkout path for a worktree nested in the main checkout (A2).
  - **Sanitizing:** for A10, ESC `\27[31m`, NUL, `\n` and 5,000 characters all come out cleaned and cut to 80 characters with `…`.
  - **Views:** a plain shell, and the pane matching the given own pane ID, are not views. An unknown `agent_status` becomes `unknown`. Ended is tracked across two snapshots, and the view is dropped when the pane is gone.
  - **Order:** the sort order is correct.
- [X] T005 Create `lua/specforge/herdr.lua`, the transport part:
  - **`socket_path()`:** `$HERDR_SOCKET_PATH`, else `(vim.g.specforge or {}).herdr_socket`, else `~/.config/herdr/herdr.sock` (R9).
  - **`ALLOWED = {ping=true, ['session.snapshot']=true, ['events.subscribe']=true, ['pane.focus']=true}`**
  - **`request(method, params, cb)`:**
    - `error()` immediately for any method not in `ALLOWED` (FR-008).
    - Otherwise open a new `vim.uv` pipe, write one JSON line with a unique `id`, read one line, close, and call `cb(nil, result)` or `cb(err)`.
    - Timeouts: 2 s to connect and 3 s for the reply. A timeout counts as "not reachable".
    - Map `ENOENT` to `Herdr is not running (no socket at <path>)`, and `ECONNREFUSED` or a timeout to `Herdr is not reachable`.
    - Every callback runs through `vim.schedule`.
  - **`subscribe(subs, on_line, on_end)`:** an opened pipe that expects `subscription_started` first. It calls `on_line(obj)` for each later line, and `on_end(reason)` once, on EOF, an error line (`events lost` for `events_lost`, otherwise `<code>: <message>`) or a socket error. Returns a handle with `close()`.
  - **Validation:**
    - `validate_ping(r)` checks the required `ping` fields from the data model, and returns `version too old` when the version is below `0.9.5` (numeric semver comparison).
    - `validate_snapshot(r)` checks the required snapshot fields and the types of the optional ones, returning the path of the first failing field, for example `snapshot.panes[2].pane_id`.
- [X] T006 In `lua/specforge/herdr.lua`, add the connection state machine `M.start(on_change)` and `M.stop()`, following the data model diagram:
  - **On connect:** `connecting` → `ping` → subscribe (session-wide types from the [contract](contracts/herdr.md), plus one `pane.agent_status_changed` with `pane_id` for every pane in the last snapshot) → `session.snapshot` → `live`. Subscribing comes **before** reading.
  - **On any event line:** a single 100 ms timer re-reads the snapshot. If the pane IDs changed, it opens a new subscription first, then closes the old one, then reads.
  - **On `on_end`, or a failed read while `live`:** go to `uncertain` with the reason, then reconnect after 0.5, 1, 2, 5 and then 10 seconds (no longer than 10 s).
  - **When `ping` fails:** go to `unavailable` with the reason, and retry with the same back-off.
  - **When validation fails, or the version is too old:** go to `incompatible`. Do not retry.
  - **`on_change(state)`:** called with `{status, reason, version, snapshot, confirmed_at}` after every change of status and every successful read.
  - **`M.stop()`:** closes every handle and timer, and invalidates callbacks still in flight through a session counter.
  - Also add `M.focus(pane_id, cb)`, which calls `request('pane.focus', {pane_id=…})`.
- [X] T007 In `tests/agents.lua`, add Herdr-layer tests against the fake server, with no dashboard:
  - **A5:** after `lose_events()`, the status is `uncertain` with `events lost` until the next snapshot is read, then `live`. The same holds after `drop_streams()`, and after `stop()` and `start()` with a changed snapshot. No `on_change` with `live` carries a snapshot from before reconnecting.
  - **A6:** an `emit` between the subscription and the snapshot still ends in the server's final state.
  - **A7, Herdr part:** no socket gives `unavailable` with "not running". A refused connection gives "not reachable". Version `0.9.3` gives `incompatible` with "Herdr 0.9.3 found; SpecForge needs 0.9.5 or later". A snapshot without `panes` gives `incompatible`, naming `snapshot.panes`.
  - **A9:** `request('agent.prompt', {})` raises an error. After all cases, every method in the fake server's `requests` log is in `ALLOWED`.
  - **A11:** after `M.stop()` the fake server sees every stream closed, and no further `on_change` fires.
  - **Re-subscribing:** a new pane in the snapshot followed by an `emit` leads to a new subscription that includes that pane's `pane.agent_status_changed`.
- [X] T008 In `lua/specforge/agents.lua`, add `read_context(checkout, cb)`:
  - Run `git -C <checkout> symbolic-ref --short -q HEAD` through `vim.system`. A nonzero exit means a detached HEAD.
  - Read `<checkout>/.specify/feature.json` with `uv.fs_open` inside the checkout. Use `observer._resolve_within`, so a symlink leading out of the checkout is refused, and take its `feature_directory` when it is a string. Ignore a missing or invalid file.
  - Call `cb({branch, current})`.
  - Record every checkout read in `M._read_log` (a test hook). Callers invoke it only for checkouts that contain an agent.
  - Add `M.build(snapshot, checkouts, observations, own_pane_id, seen, cb)`. It reads the context of each checkout containing agents, places every view, and returns `{by_feature = {[checkout]={[feature_id]={views}}}, unknown = {[checkout]={views}}, outside = n, seen}`. The feature IDs come from the Feature 001 observation of each checkout. A checkout without an observation gives the reason `checkout not yet observed`.

## Phase 3 — US1: See which agents work on which feature (P1, MVP)

**Independent check:** with the fake server holding the A1 snapshot, open the dashboard and expand both projects:
- Each agent shows under the right feature, with its state and `[label]`, `[branch]` or `[current]`.
- The agent labelled `999` is under "Feature unknown" with "label names no feature".
- The agent outside the checkouts only adds to `1 outside registered projects`.
- The shell and SpecForge's own pane are not listed.
- The fixture inventory and bytes are unchanged.

- [X] T009 [P] [US1] In `tests/agents.lua`, add the dashboard cases:
  - **A1, in full:** placement, sources, the "Feature unknown" group with its reasons, the outside count, an empty `M._read_log` for the outside directory, no shell row, and no own-pane row with `vim.env.HERDR_PANE_ID` set.
  - **A12:** run `git checkout -b 003-z` in a checkout with an unlabelled agent, then `emit` an event. The agent moves to `003-a` with `[branch]`.
  - **A7, dashboard part:** with no socket, the Herdr line reads `Herdr: unavailable — Herdr is not running (no socket at …)`, every feature line ends in `· agents: Herdr unavailable`, and opening an artifact from the dashboard still works.
  - **After every case:** the fixture inventory and bytes are unchanged.
- [X] T010 [US1] In `lua/specforge/dashboard.lua`, render the agent data of the [dashboard changes](contracts/observer.md) from a new `S.herdr` (the last `on_change` state) and `S.agents` (the result of `agents.build`):
  - **Herdr line:** after `HINTS`, exactly in one of the four forms of the contract.
  - **Feature lines:** replace `' · execution: unavailable'` with `' · agents: '` followed by either `none`, counts by state in the sort order (`1 blocked, 1 working`), `Herdr unavailable`, `Herdr incompatible` or `uncertain`.
  - **Expanded feature:** replace `Execution status: unavailable (no live agent observation)` with one row per agent, `Agent <name> (pane <id>)  <state>  "<status_text>" (agent-reported)  [<source>]`, or with `No agent is working on this feature.` when there are none.
  - **"Feature unknown":** after a project's features, add a `Feature unknown` group listing each agent with `— <reason>`.
  - **Rows and text:** agent rows have `{kind='agent', id='g:'..pane_id, pane_id=…}`, and all text goes through `agents.sanitize`. While the status is `uncertain`, each agent row adds `UNCERTAIN — <reason>`.
- [X] T011 [US1] In `lua/specforge/dashboard.lua`, tie the Herdr connection to the dashboard's lifetime:
  - **Start:** `M.open` calls `herdr.start(on_change)` alongside the existing `M.refresh`, and neither waits for the other.
  - **On change:** `on_change` stores the state. When it carries a snapshot, it calls `agents.build` with the registered checkouts (`S.order`), their observations (`S.projects[path].obs`), `vim.env.HERDR_PANE_ID` and `S.seen`, then calls `render()`.
  - **After an artifact refresh:** a completed Feature 001 refresh rebuilds the agent placement from the last snapshot, with no new Herdr request.
  - **Stop:** the `BufWipeout` autocmd and `M.close` call `herdr.stop()` and clear `S.herdr`, `S.agents` and `S.seen`. `M._reset` clears them too.
- [X] T012 [US1] Keep the older suites away from any real Herdr, because both open the dashboard and Herdr sets `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` in every pane (constitution V).
  - **Both suites:** at the top of `tests/observer.lua` and of `tests/reader.lua`, before any `require('specforge.…')`, set `vim.env.HERDR_SOCKET_PATH = TMP .. '/no-herdr.sock'` (a path that does not exist) and `vim.env.HERDR_PANE_ID = nil`.
  - **`tests/observer.lua`:** replace the assertion `t:find('execution: unavailable', 1, true)` (test `US2: dashboard expands with Enter…`) with a check for `agents: Herdr unavailable`. Keep the `no execution claims` check, adjusting its pattern if it now matches the new words.
  - Run both suites from inside a Herdr pane to check that they never connect to the session. Then run T009.

## Phase 4 — US2: Notice state changes as they happen (P1)

**Independent check:** with the dashboard open on the fake server:
- Switching an agent from working to blocked (with `state_labels.blocked = "Keep old summaries?"`) to idle to done updates its row within 2 s each time, with no key press.
- Releasing the agent shows `ended`, and closing the pane removes the row.
- `lose_events()` shows `UNCERTAIN` on every agent row until the next snapshot.

- [X] T013 [P] [US2] In `tests/agents.lua`, add the dashboard cases:
  - **A3:** each state change with `set_snapshot` + `emit('pane.agent_status_changed', …)` is visible in the buffer within 2,000 ms, measured with `uv.hrtime`. The blocked row shows `"Keep old summaries?" (agent-reported)`.
  - **A4:** a snapshot in which the pane remains but is no longer an agent shows `ended`. A snapshot without the pane removes the row. Both happen within 2,000 ms.
  - **A5, dashboard part:** after `lose_events()`, every agent row and the Herdr line say `UNCERTAIN`, and both clear after reconnecting.
  - **A11, dashboard part:** close with `q`, change the snapshot, then reopen. Until the first snapshot, no agent row is shown, and the earlier `ended` agent is gone.
  - **Cursor:** stays on the same agent row (same `id`) across a re-render that reorders agents.
- [X] T014 [US2] In `lua/specforge/dashboard.lua`, make re-rendering after a Herdr change keep the cursor on the row with the same `id`. If that row disappeared, use the nearest row at the same position or above. This reuses the logic `render()` already has for refresh, made to work with `agent` rows. Make sure `on_change` while the dashboard buffer is gone does nothing. Run T013.

## Phase 5 — US3: Jump to a blocked agent (P2)

**Independent check:** `f` on an agent row sends exactly one `pane.focus` with that `pane_id` to the fake server.

- [X] T015 [P] [US3] In `tests/agents.lua`, add **A8**:
  - `f` on an agent row logs exactly one `pane.focus` with the right `pane_id`.
  - `f` on a row whose pane the fake server reports as unknown shows the message `Agent pane <id> is gone` and triggers one more `session.snapshot`.
  - `f` on a feature row shows `Put the cursor on an agent to focus it` and sends no request.
  - **A9 again:** the full request log of all dashboard cases contains only allowed methods.
- [X] T016 [US3] In `lua/specforge/dashboard.lua`, map `f` (description `Focus agent pane in Herdr`) to a function that:
  - on an `agent` row, calls `herdr.focus(row.pane_id, …)`. On an error it calls `message('Agent pane <id> is gone')` and asks `herdr` for an immediate re-read (add `M.resync()` to `lua/specforge/herdr.lua`, which starts the same re-read an event starts).
  - on any other row, calls `message('Put the cursor on an agent to focus it')`.

  Change `HINTS` to `[j/k] move  [Enter] expand/open  [f] focus agent  [a] add  [d] discover  [r] refresh  [x] remove  [v] vocabulary  [q] close`. Run T015.

## Phase 6 — Polish and cross-cutting

- [X] T017 [P] Update `tests/offline.sh`:
  - Change the profile to `(version 1)(allow default)(deny network*)(allow network* (remote unix-socket))`. Keep the probe that requires `https://example.com` to fail.
  - Add `sandbox-exec -p "$profile" nvim --headless --clean -l tests/agents.lua || status=$?`.
  - Update the header comment to name the three suites and the Unix-socket exception (R11).
- [X] T018 [P] Create `tests/herdr_live.sh` (POSIX `sh`, `set -eu`), the Q-live check of the [quickstart](quickstart.md):
  1. Exit 0 with `herdr_live: herdr not installed; skipped` when `command -v herdr` fails.
  2. Create a `mktemp -d` folder. Run `HOME=<tmp>/home herdr server` in the background, and wait up to 5 s for `<tmp>/home/.config/herdr/herdr.sock`. Add `trap` cleanup that runs `HOME=… herdr server stop`, kills the process and removes the temporary folder, also on failure.
  3. With `HERDR_SOCKET_PATH` pointed at that socket, run `nvim --headless --clean -l tests/herdr_live.lua` (new file). It uses `lua/specforge/herdr.lua` and `vim.system({'herdr', …})` to check the following, each with a clear failure message:
     - `ping` returns version 0.9.5 or later
     - `validate_snapshot` passes
     - a workspace created with `herdr workspace create --cwd <tmp git repo> --no-focus` shows that `cwd`
     - `herdr pane report-metadata <PANE_ID> --source manual --token specforge_feature=004` shows up in the pane's `tokens`
     - a subscription receives `pane_agent_detected` and `pane.agent_status_changed` after `pane.report_agent`. This request is sent by the test itself over a raw pipe, not through `herdr.lua`, because it is not on the allow-list.
     - a stream that does not read for 3,000 `workspace.report_metadata` calls ends with `events lost`
     - `M.focus` on the existing pane succeeds, and on `w99:p99` fails.
  4. Print `herdr_live: ok (<version>)`.
- [X] T019 [P] Update `docs/research/2026-11-29-herdr.md`:
  - Tick the open item "verify the event payloads and how event loss is signalled", with a link to `specs/004-herdr-agent-observer/research.md` R3–R5.
  - Tick "Decide whether SpecForge's coordinator lives in Neovim…", with a link to R1.
  - Under "Checked against …", add that `AgentStatus` also has `done`.
  - Update the header comments of `lua/specforge/dashboard.lua` and `tests/observer.lua` to mention agent rows.
- [X] T020 From a clean checkout, run:
  - `nvim --headless --clean -l tests/observer.lua`
  - `nvim --headless --clean -l tests/reader.lua`
  - `nvim --headless --clean -l tests/agents.lua`
  - `tests/offline.sh`
  - `tests/herdr_live.sh`

  Record the commit and the results in a new `specs/004-herdr-agent-observer/verification.md`, under "Implementer record".
- [ ] T021 The maintainer dogfoods, following the quickstart's Dogfooding section (SC-007), on SpecForge itself and at least one other project:
  - agents on at least two features, one in a worktree and one labelled with the CLI command
  - the source in brackets for each agent
  - a blocked state seen within about 2 s
  - `f` reaching that agent
  - closing and reopening the observer.

  Record the findings, the Herdr version and the tested commit in `specs/004-herdr-agent-observer/verification.md`.
- [X] T022 Independent Review 1 (full), by a separate agent session with no access to the implementer's reasoning:
  - Check every FR and SC against the tested commit. The reviewer may write new probes.
  - Classify each finding as a blocker, a limitation or a note (constitution VI).
  - Judge the expected limitations in the quickstart only against their stated scope.

  Record the review in `specs/004-herdr-agent-observer/verification.md`.
- [X] T023 Independent Review 2 (confirmation only):
  - Check that each Review 1 blocker is fixed and has a regression test.
  - Check that all five runners in T020 pass.
  - Do not explore. Report only problems that a fix directly caused.

  Record the review in `specs/004-herdr-agent-observer/verification.md`.
- [ ] T024 Maintainer decision: accept, with the listed limitations approved, or reject. Record it in `specs/004-herdr-agent-observer/verification.md`. There is no third review.

## Dependencies

- T001 and T002 come before every test task.
- T003 → T004, T008, T010. T005 → T006 → T007, T011, T016. T008 → T011.
- US1 (T009–T012) needs Phase 2. US2 (T013–T014) needs T010–T011. US3 (T015–T016) needs T010–T011. US2 and US3 do not depend on each other.
- The isolation part of T012 (the environment variables in both suites) must land before T011, because from T011 on opening the dashboard connects to Herdr. The assertion change in T012 must land together with T010, because T010 changes the line that `tests/observer.lua` asserts.
- T017 needs T001. T018 needs T005–T006. T020 needs T001–T019. T021 needs T020. T022 needs T020–T021. T023 needs T022 and its fixes. T024 needs T023.

## Parallel work

- **Phase 1:** T001 ∥ T002.
- **Phase 2:** T003 ∥ T005, then T004 ∥ T006, then T007 ∥ T008.
- **Phase 3:** T009 (tests) can be written alongside T010.
- **After Phase 3:** US2 (T013, T014) and US3 (T015, T016) can proceed in parallel, because they touch different parts of `dashboard.lua`. Merge with care.
- **Phase 6:** T017 ∥ T018 ∥ T019.

## Implementation strategy

1. **MVP = Phases 1–3 (US1):** the dashboard shows the agents under their features from a confirmed snapshot. It is already useful in a Herdr pane, and can be dogfooded right after T012.
2. **Then US2:** live updates and the uncertain marking, with the 2-second limit.
3. **Then US3:** the `f` key.
4. **Then Phase 6:** the offline and live boundary checks, the clean run, dogfooding, and the two reviews.

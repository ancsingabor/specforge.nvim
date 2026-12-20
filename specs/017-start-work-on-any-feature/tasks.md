---
description: "Task list for 017: starting work on any feature"
---

# Tasks: Starting Work on Any Feature

**Input**: Design documents from `specs/017-start-work-on-any-feature/`: [plan](plan.md), [spec](spec.md), [research](research.md), [data model](data-model.md), [dashboard contract](contracts/dashboard.md), [Herdr contract](contracts/herdr.md), [validation guide](quickstart.md).

**Tests**: the new offline suite `tests/start_any.lua` (cases T1–T10 of quickstart.md) and Q-live-017 in `tests/herdr_live.lua` are the boundary checks Constitution VI and VIII require. Each story's cases are written in that story's phase, after its code. Existing suites (`observer`, `reader`, `agents`, `workspaces`, `inbox`, `waiting`, `usage`, `sync`) must stay green.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no unfinished dependency).
- **[Story]**: US1 to US4, as in spec.md.

---

## Phase 1: Setup

- [X] T001 Create `tests/start_any.lua`, modelled on the head of `tests/sync.lua`: a header comment (Feature 017, cases T1–T10 of `specs/017-start-work-on-any-feature/quickstart.md`, run with `nvim --headless --clean -l tests/start_any.lua`, the real Herdr and the maintainer's state are never reached); isolated `XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` under a short `/tmp/sfa-XXXXXX` folder set **before** any SpecForge module loads; then `local T = dofile(ROOT .. '/tests/support.lua')`. Add a fixture builder `make_proj()` that creates a scratch Spec Kit repository `proj` (`.specify/` with `init-options.json`, a commit with `specs/001-base/spec.md` on `main`), registers it, and adds plain-git worktrees: `proj-002` on new branch `002-alpha`, `proj-003` on `003-beta`, `proj-misc` on `misc`, and `proj-gone` whose folder is then deleted (so `git worktree list --porcelain` marks it `prunable`). End with a summary line and a nonzero exit on any failed assertion, as the other suites do. Leave a placeholder `-- cases` section.
- [X] T002 In `tests/offline.sh`, add `sandbox-exec -p "$profile" nvim --headless --clean -l tests/start_any.lua || status=$?` after the `sync` line, and add Feature 017 (start_any: starting work on any feature) to the header comment's list of suites.

---

## Phase 2: Foundational (shared by every story)

**⚠️** US1–US4 depend on this phase.

- [X] T003 [P] In `lua/specforge/ui.lua`, add `{ 'SpecForgeUnregistered', 'SpecForgeDim' }` to `M.STYLES` after `SpecForgeStale`, `M.UNREGISTERED = 'SpecForgeUnregistered'` next to `M.STALE`, and a line in the header comment's style list: `SpecForgeUnregistered -> SpecForgeDim   Feature 017: a worktree not registered yet; slice D picks the style`. Do not add it to the `?` legend (slice D).
- [X] T004 [P] In `lua/specforge/herdr.lua`, add `['pane.process_info'] = true` to the read allow-list (next to `['pane.read']`, with the comment `-- Feature 017: first pane decision`), and a helper `M.process_info(pane_id, cb)` beside `M.read_pane` that calls `M.request('pane.process_info', { pane_id = pane_id }, cb)`. Update the module header: Feature 017 adds the read method `pane.process_info` (contracts/herdr.md).
- [X] T005 [P] In `lua/specforge/workspaces.lua`, add `M.own_features(w)` (data-model.md, "Unregistered worktree"; research R2): returns the sorted, distinct feature ids of a worktree entry `w` from `repo.worktrees`: `w.branch` if `observer.is_feature_dir_name(w.branch)`, and the id of `w.current` (`specs/<id>`) if that id is a feature folder name. Nil fields are skipped. Pure function, no I/O.
- [X] T006 In `tests/support.lua`, extend the fake Herdr server (contracts/herdr.md):
  - snapshot `tabs[]` entries `{ tab_id, workspace_id, number, pane_count }`, kept in step with `worktree.create`, `worktree.open` and `tab.create` (`number` counts from 1 per workspace; `pane_count` 1);
  - `pane.process_info` → `{ type = 'pane_process_info', process_info = { pane_id, shell_pid = 100, foreground_process_group_id = fs.fg[pane_id] or 100 } }` (implementation: the result key is `process_info`, as in the 0.9.5 schema; this line first said `process`), failing with code `pane_not_found` when `fs.fail_process_info` is set;
  - `pane.read` with `source = 'visible'` answers `fs.screens[pane_id]` when set, defaulting to `'user@host proj % '` for a pane with no agent;
  - `worktree.open` result already has `root_pane`; also return `tab` and `already_open` (false for a new workspace, true when it existed), matching the 0.9.5 schema.
  - Keep every existing suite green: `sh tests/offline.sh`.

**Checkpoint**: all existing offline suites still pass; nothing calls the new code yet.

---

## Phase 3: User Story 1 — See and register a project's unregistered worktrees (P1) 🎯 MVP

**Goal**: a registered project shows its plain-git worktrees that have own features as dimmed rows; `a` registers one, `D` registers all, each after one confirmation, logged and guarded.

**Independent test**: T1–T5 (quickstart.md).

- [X] T007 [US1] In `lua/specforge/workspaces.lua`, add `M.read_unregistered(repo, members, cb)` (research R1, R2; data-model.md): runs in `spawn`. For each `w` in `repo.worktrees` after the first, keep it only if `not members[w.path]`, `not w.bare`, `not w.prunable`, and `uv.fs_stat(w.path)` is a directory. For each kept `w`: check `.specify` with the same boundary-checked listing `observer.check_project` uses (`marker_state`; expose it from `observer.lua` as `M._marker_state` if needed, without changing its behaviour), and read `w.current = read_current(w.path)` (64 KiB cap, resolved inside the worktree). Then `own = M.own_features(w)`. Return the list `{ path, branch, current, own, main = repo.main_checkout }` with `#own > 0`, sorted by path. Read nothing else; open no other file; call no Git (FR-002, FR-003).
- [X] T008 [US1] In `lua/specforge/dashboard.lua`, keep `S.unregistered = {}` (main checkout → list from T007; reset in `M._reset()` and on `M.open()`). After `M._read_repos` has read every repository, call `workspaces.read_unregistered(repo, S.members, cb)` once per distinct `repo.common_dir` among the `repo` groups of `tree()`, store the result under `repo.main_checkout`, then `render()`. Guard the callback with `S.session`. Do it also after 016's `refresh_all('registry')` and `refresh_one`, so a registration in another tab removes the dimmed row (spec edge case).
- [X] T009 [US1] In `lua/specforge/dashboard.lua` render, inside each `repo` group after its registered worktree rows (and before its missing rows), add one line per entry of `S.unregistered[g.main]`: `string.format('%s  %s  (not registered) · %d feature%s', pad, safe(vim.fs.basename(e.path)), #e.own, #e.own == 1 and '' or 's')` with the whole text marked `ui.UNREGISTERED`, and row data `{ kind = 'unregistered', id = 'u:' .. e.path, path = e.path, main = e.main, own = e.own }`. The row has no expand marker and `<CR>` does not expand it (FR-001a). Sanitize names as worktree rows do.
- [X] T010 [US1] In `lua/specforge/workspaces.lua`, add `M.register_worktrees(project, paths, cb)` (research R3; data-model.md, "Action log additions"): in `spawn`, take `herdr.begin_action('register')`; if refused, return `refuse('register', project, nil, 'another action is running (' .. running .. '); try again')`. For each path in order: `observer.check_project(path)` (awaited), then `registry.add(res.path)`; record a step `{ step = 'register', ok, error }` per path with the path in the error text when it fails; continue after a failure (FR-016). `herdr.end_action(token)` in all cases (pcall as `run_co` does). Result `ok` (all ok), `partial` (some ok), `failed` (none ok). Log with `M.log({ action = 'register', project = project, steps = steps, result = result })`. Add `register = 'developer: confirmed dialog'` to `AUTH` and `register = 'registered'` stays in `STEP_TEXT`. Return `{ result, steps, registered = { paths… }, failed = { {path, error}… } }`.
- [X] T011 [US1] In `lua/specforge/dashboard.lua`, change `a` and add `D` (contracts/dashboard.md, "Keys"):
  - `a`: if `current_row()` is `kind = 'unregistered'`, call a new `register_rows(main, { path })`; otherwise call `M.prompt_register()` as today.
  - `D` (new, `map('D', function() M.register_all() end, 'Register all unregistered worktrees of the project')`): on a `project` row use its path's group main; on an `unregistered` row use `row.main`; on any other row say `Put the cursor on a project or an unregistered worktree to register its worktrees.` With no entries in `S.unregistered[main]` say `No unregistered worktrees under <project>.`
  - `register_rows(main, paths)`: refuse with today's texts if `S.acting` is recent or `inbox.sending()` (no Herdr check: registering works without Herdr). Confirm with `confirm_select` — lines `Register <home_short(path)>?` for one, or `Register N worktrees of <project>?` followed by one `  <home_short(path)>` line each for `D`; items `Register` (one) / `Register all` (`D`), and `Cancel`. On cancel: `workspaces.refuse('register', main, nil, 'cancelled at the confirmation', 'cancelled')` and say `Registration cancelled; nothing was changed.` On confirm: `acting(...)` → `workspaces.register_worktrees(main, paths, k)`, then for each registered path `add_member(path)` and update `S.layout` as `M.register` does, `refresh_one` each, re-read the unregistered list (T008), and say `Registered <path>.`, `Registered N worktrees of <project>.`, or `Registered N of M worktrees; FAILED <path>: <reason>.` (FR-004–FR-006, FR-014–FR-016).
- [X] T012 [US1] In `lua/specforge/dashboard.lua`, make `w`, `A`, `X` and `<CR>` on an `unregistered` row say `<name> is not registered: press a to register it, or D for all of this project's worktrees.` and do nothing else (no Herdr request, no log). `x` on it says the same (it has no record). Check `current_row().kind == 'unregistered'` at the top of `M.open_workspace`, `M.start_agent`, `M.close_workspace`, `M.activate` and `M.remove_selected` (FR-001a).
- [X] T013 [US1] In `tests/start_any.lua`, add cases T1–T5 (quickstart.md): **T1** dimmed rows for `proj-002` and `proj-003` with `· 1 feature`, none for `proj-misc` and `proj-gone`; `workspaces._git_calls` holds only the subcommands 010 already makes (`rev-parse`, `worktree list`, `for-each-ref`, `symbolic-ref`, and the `self` reads for registered worktrees); no new record in `registry.dir()`; wrap `vim.uv.fs_open` to record paths and check none is outside the registry, the state folder, `proj` and its worktrees. **T2** `w`, `A`, `X`, `<CR>` on `proj-002` give the not-registered message; the fake server got no request; `actions.jsonl` unchanged. **T3** `a` on `proj-002`: decline → one `cancelled` record, no record file; confirm → the record file equals what `registry.add(<canonical path>)` writes, one `register` record with one ok step, `proj-002` is a `worktree` row, `proj-003` still `unregistered`. **T4** remove `proj-003/.specify` after listing, add `proj-004` on `004-gamma`, refresh, `D` on `proj` and confirm once: the dialog lines name 2 worktrees, `proj-004` registered, the record is `partial` with `proj-003` in the failed step, the message names it. **T5** hold `herdr.begin_action('test')`, `D`, confirm: refused with `another action is running`, nothing registered; release the token. **T3b** with `proj-003` still dimmed, register it from a child Neovim using 016's `other_tab` helper from `tests/sync.lua` (copy it): within 5 s `proj-003` is a `worktree` row and no longer `unregistered` (spec edge case). Stub confirmations by replacing `vim.ui.select` as `tests/workspaces.lua` does.

**Checkpoint**: T1–T5 pass; `a` on other rows behaves as before.

---

## Phase 4: User Story 2 — `A` on a feature without a workspace (P1)

**Goal**: one confirmation opens the workspace and starts the agent in its first pane; no blank tab; nothing typed.

**Independent test**: T7, T8 (first half), T10 (quickstart.md).

- [X] T014 [US2] In `lua/specforge/workspaces.lua` `M.open()` (research R4): accept `opts.agent` (an agent config). In the `workspace` step, also set `ctx.root_pane = type(res.root_pane) == 'table' and res.root_pane.pane_id or nil` and `ctx.already_open = res.already_open == true`. When `opts.agent` is set, insert `step_agent(name, opts.agent)` after the label step and before `step_focus()`, and set the plan's `action = 'start_agent'`. If `ctx.already_open` is true, the agent step runs the first pane decision of T018 instead of using `root_pane` blindly (until T018 exists, it fails with `the workspace already existed; press A again`). If `root_pane` is missing, the agent step fails with `incompatible Herdr interface: worktree_opened without root_pane`. Never add `step_start_line` here (FR-012).
- [X] T015 [US2] In `lua/specforge/workspaces.lua` `M.start_agent()`: replace the refusal `the feature has no workspace; press w first` with a call to the same body as `M.open(checkout, name, { agent = cfg, base = opts.base, replace_label = opts.replace_label }, cb)` (give `start_agent` an `opts` parameter for the dialog's choices). The main-checkout refusal of `open` stays. In `M.describe()`, when the outcome's action was `start_agent` and the `agent` step failed after a `workspace` or `worktree` step succeeded, append `. Press A again to start the agent (in the first pane if it is idle, otherwise in a new tab)` (FR-016a), and do not add the generic `Press w on the feature to finish` text in that case.
- [X] T016 [US2] In `lua/specforge/dashboard.lua` `M.start_agent()` (contracts/dashboard.md): keep the agent-config and `gate()` refusals first (FR-013). When `info.status` has no workspace, call `open_feature(row.path, fid, on_done, { agent = cfg })` instead of the old warning. Give `open_feature` an optional 4th parameter: with `agent`, the dialog's first line is `Open <fid> and start agent <kind>?`, a last plan line `  Agent     <kind> in the first pane (nothing typed)` is added, the confirm item is `Open and start agent` (tag choices as today), the cancel record is `refuse('start_agent', …, 'cancelled')`, and the run calls `workspaces.start_agent(path, fid, k, { base, replace_label })`. A complete status (`only_focus`) never happens here because there is no workspace. Success message: `Opened <fid> and started agent <kind> in its first pane.`
- [X] T017 [US2] In `tests/start_any.lua`, add **T7**, **T8** (first half) and **T10**: register `proj-002` first. **T7** agent `claude` configured, `A` on `002-alpha`, confirm: the fake server's request log, filtered to action methods, is exactly `worktree.open`, `workspace.report_metadata`, `agent.start` (with `pane_id` equal to the returned `root_pane.pane_id`), `workspace.focus`; no `tab.create`, no `pane.send_*`; one `actions.jsonl` record `start_agent` with steps `workspace`, `label`, `agent`, `focus`, all ok. **T8 (first half)** `fs.fail_once('agent.start', 'unsupported_agent_kind')`: result `partial`, the workspace exists in the snapshot, the message contains `Press A again`. **T10** with no agent configured, and separately with Herdr stopped: `A` on a feature without a workspace gives today's refusal, the fake server got no action request (FR-008, FR-012, FR-013, FR-015, FR-016a, SC-003).

**Checkpoint**: T7, T8 (first half), T10 pass; `A` on a feature with a workspace still adds a tab as before.

---

## Phase 5: User Story 3 — `A` reuses an idle, empty first pane (P2)

**Goal**: `A` starts the agent in the first pane when it is an idle, empty shell; otherwise a new tab. Best-effort (research R5).

**Independent test**: T8 (second half), T9 (quickstart.md), and Q-live-017.

- [X] T018 [US3] In `lua/specforge/workspaces.lua`, add the first pane decision (research R5; data-model.md, "First pane decision"): `local function first_pane(snap, workspace_id)` inside the action coroutine returns `{ pane_id, reuse, reason }`. Checks, in order, stopping at the first that is not `true`: (1) `single_pane`: the workspace's tab with the lowest `number` in `snap.tabs` has `pane_count == 1` and exactly one pane in `snap.panes` with that `tab_id`; (2) `no_agent`: that pane's `agent` and `display_agent` are nil/`vim.NIL`; (3) `no_command`: `herdr.process_info` (awaited) returns a `shell_pid` and `foreground_process_group_id == shell_pid`; (4) `nothing_typed`: `herdr.read_pane(pane_id, 'visible')` text, ANSI stripped, last non-empty line with trailing spaces trimmed, ends with one of `M.PROMPT_CHARS` (default `{ '$', '%', '#', '>', '❯', '➜', 'λ' }`, overridable by `vim.g.specforge.prompt_chars`, a list of strings). A failed or timed-out read gives `unknown` (FR-011). Reasons: `the first tab has more than one pane`, `an agent runs there`, `a command is running`, `text is typed at the prompt or the prompt is not recognised`, `<check> could not be read`.
- [X] T019 [US3] In `lua/specforge/workspaces.lua` `M.start_agent()` (workspace exists): before the `tab` step, add a step `first_pane` that runs `first_pane(fresh snapshot, st.workspace.workspace_id)` and always returns `true`; when `reuse`, set `ctx.root_pane = pane_id` and `ctx.reused = true`; otherwise return `true, nil, 'first pane not empty: ' .. reason`. Make the `tab` step skip itself (no `tab.create`) when `ctx.reused`, without adding a log step. Use the same decision in T014's `already_open` case. In `M.describe()`, add `STEP_TEXT.first_pane = 'first pane'`, and in the dashboard's success message say `Started agent <kind> in the first pane of <fid>.` when reused, else `Started agent <kind> for <fid> in a new tab (first pane not empty: <reason>).` (contracts/dashboard.md, "Messages"; FR-009, FR-010, FR-015).
- [X] T020 [US3] In `tests/start_any.lua`, add **T8 (second half)** and **T9**: after T8's partial start, `A` again with a working kind: `first_pane` ok without `skipped`, `agent.start` in the root pane, no `tab.create`. **T9** five sub-cases on a workspace with an idle first pane, each set up on the fake server, then `A` and confirm: (a) an agent in the first pane (set the pane's `agent`); (b) `fs.fg[pane] = 200`; (c) `fs.screens[pane] = 'user@host proj % git sta'`; (d) `fs.fail_process_info = true`; (e) a second pane in the first tab. Each: `tab.create` was sent, `agent.start` used the new tab's pane, no request named the first pane except the two reads, and the `first_pane` step's `skipped` names the reason. Then a second `A` on the T7 feature adds a second tab with a second agent (SC-004, SC-005).
- [X] T021 [P] [US3] In `tests/herdr_live.lua`, add **Q-live-017** after Q-live-008 (it needs the headless server and a scratch repository, as Q-live-005): add a plain-git worktree, `worktree.open` it and check `root_pane.pane_id` is present; wait until the shell is ready (`agent.start`-style retry on `pane.read` until a prompt line appears, at most 15 s); run the first pane decision through a small exported test hook (`workspaces._first_pane`) and check `reuse = true`; `pane.send_text` `echo hi` without Enter → check 4 fails; clear it (`pane.send_keys` `C-u`, test-only), run `sleep 30` with Enter → check 3 fails; finally, with unsubmitted text at the prompt, call `agent.start` once with the fake agent kind and print what happened (`herdr_live: Q-live-017 agent.start with typed text: <result>`). Write `herdr_live: Q-live-017 ok`, and name Q-live-017 in the header comments of `tests/herdr_live.lua` and `tests/herdr_live.sh`. Record step 4's outcome under R5 in `specs/017-start-work-on-any-feature/research.md` ("Verified at implementation"). If check (a) cannot pass on the default prompt, set the first pane decision to always return `reuse = false` and tell the maintainer (research R5).

**Checkpoint**: T8, T9 and Q-live-017 pass.

---

## Phase 6: User Story 4 — The main checkout's "No features" line (P2)

**Goal**: the main checkout says `No features here; N in worktrees below.` when its worktrees have own features.

**Independent test**: T6 (quickstart.md).

- [X] T022 [US4] In `lua/specforge/dashboard.lua`, at the `No features: no feature folders under specs/.` line (in `checkout_body`, about line 812): when `path` is a repo group's main checkout and not `filter`, compute N = the number of distinct ids in `workspaces.own_features(w)` over the group's registered linked worktrees (`worktree_entry(S.repos[path], wpath)` for each `g.worktrees` path, whose `current` is already read) and its `S.unregistered[path]` entries (`e.own`). If N > 0, draw `    No features here; N in worktrees below.` instead; otherwise keep the old text (FR-007; research R6). Pass the group or N into `checkout_body` rather than recomputing `tree()`.
- [X] T023 [US4] In `tests/start_any.lua`, add **T6**: a second fixture `proj2` whose `main` has no `specs/`, with worktrees on `005-x` (registered) and `006-y` (unregistered): the main checkout's line is `No features here; 2 in worktrees below.`; after removing both worktrees (`git worktree remove`) and refreshing, the old `No features: no feature folders under specs/.` line is back.

**Checkpoint**: T6 passes.

---

## Phase 7: Polish and cross-cutting

- [X] T024 [P] In `README.md`, add one short paragraph in the dashboard section: worktrees of a registered project that are not registered yet, and have their own feature, show dimmed under it; `a` on one registers it, `D` registers all of them, each after a confirmation; `A` on a feature without a workspace opens it and starts the agent in its first pane, and on a workspace whose first pane is an idle shell starts it there, otherwise in a new tab. Mention the optional setting `vim.g.specforge.prompt_chars` (the prompt endings the idle-pane check accepts; default `$ % # > ❯ ➜ λ`). Add `D` to the key list wherever the dashboard keys are listed (`grep -n "Discover projects" README.md lua/`).
- [X] T025 [P] In `specs/005-feature-workspaces/contracts/herdr.md`, add a one-line note under the `worktree.open` row: "Feature 017 also uses `root_pane.pane_id` and `already_open` (see `specs/017-start-work-on-any-feature/contracts/herdr.md`)." Do not change anything else in that file.
- [X] T026 Make `tests/start_any.lua` read `SF_REPEAT` (default 1) and run T1, T7 and T20's second-`A` case that many times, each on a fresh fixture. Run `SF_REPEAT=10 nvim --headless --clean -l tests/start_any.lua` once and record the 10/10 result in `specs/017-start-work-on-any-feature/verification.md` (SC-001, SC-003, SC-004). Then run `sh tests/offline.sh` (every offline suite including `start_any`) and `sh tests/herdr_live.sh`; fix any failure in the existing suites caused by the new rows, keys, fake-server fields or the `start_agent` change (for example `tests/workspaces.lua` cases that expected the `press w first` refusal: update them to the new behaviour and say so in the commit). All suites pass.
- [X] T027 Dogfood (quickstart.md, "Dogfooding"; SC-008): install the branch; in SpecForge's own repository create a worktree with `git worktree add` on a feature branch, see it dimmed, register it with `a`; press `A` on a feature without a workspace and work with the agent; press `A` again for a second agent; press `w` then `A` on another feature and check the first pane is reused. Record the results, including any idle shell the decision missed, in `specs/017-start-work-on-any-feature/verification.md` for Review 1.

---

## Dependencies

- **Phase 1 → Phase 2 → stories.** T003, T004, T005 are independent; T006 is separate (`tests/support.lua`).
- **US1 (Phase 3)** needs T003, T005, T006. T007 → T008 → T009; T010 → T011; T012 any time after T009. T013 last.
- **US2 (Phase 4)** needs T006. T014 → T015 → T016 → T017. Independent of US1 (its tests register `proj-002` directly).
- **US3 (Phase 5)** needs T004, T006 and US2's T014/T015 (shared `start_agent` body). T018 → T019 → T020. T021 needs T018 only.
- **US4 (Phase 6)** needs T005 and T008 (the unregistered list). T022 → T023.
- **Polish** after the stories it documents or tests.

Story order by value: US1 (MVP, P2), then US2 (P5), then US3, then US4.

## Parallel examples

- Phase 2: T003 (`ui.lua`), T004 (`herdr.lua`), T005 (`workspaces.lua`) together, with T006 (`tests/support.lua`).
- US1 and US2 can be built side by side after Phase 2, except that both touch `workspaces.lua` and `dashboard.lua`: work on them in sequence within each file.
- US3: T021 (`tests/herdr_live.lua`) beside T019/T020.
- Polish: T024 (`README.md`) and T025 (005 contract) beside T026.

## Implementation strategy

1. **MVP:** Phases 1–3. This fixes P2: worktrees made outside SpecForge are visible and registrable from the dashboard. Check T1–T5, then try it on SpecForge's own `.worktrees`.
2. **Add US2:** `A` on any feature (P5). Check T7, T8, T10.
3. **Add US3:** first pane reuse. Run Q-live-017 early (T021): it decides whether the reuse ships enabled.
4. **Add US4:** the reworded line.
5. **Polish and Review 1.**

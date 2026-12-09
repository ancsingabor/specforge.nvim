---
description: "Tasks for 010 UX Improvements, Part Two — Project Tree"
---

# Tasks: UX Improvements, Part Two — Project Tree

**Input**: [spec](spec.md), [plan](plan.md), [research](research.md), [data model](data-model.md), [tree contract](contracts/dashboard-tree.md), [validation guide](quickstart.md)

**Tests**: these are the lean checks P1–P5 from research R7, added to the existing suites (`tests/workspaces.lua`, `tests/agents.lua`). No new suite and no new live check. Existing assertions change only where they expect worktrees as top-level rows.

**Format**: `- [ ] T### [P?] [US?] description with file path`. `[P]` means a different file with no unfinished dependency.

Story mapping (spec): **US1** worktrees under their project (P1) · **US2** agent roll-up (P1) · **US3** missing worktrees (P2) · **US4** everything per folder keeps working (P1). US4 is checked together with US1, because the regrouping is what could break it.

## Phase 1: Setup

- [X] T001 Update `VISION.md` (FR-017):
  - the Project Tree candidate becomes the `010: UX Improvements, Part Two — Project Tree` entry. Keep its text, and add "Replaces 001's flat 'one entry per worktree' (001 FR-002)";
  - "Evidence Hooks & Completion Gate" becomes `011`;
  - remove the "Candidate (… not yet ordered)" line.

## Phase 2: Foundational (blocks every story)

- [X] T002 In `lua/specforge/workspaces.lua` `parse_worktrees(out)`, also read the following lines for the current entry:
  - `HEAD <sha>` → `cur.head`;
  - `detached` → `cur.detached = true`;
  - a line starting with `prunable` → `cur.prunable = true`.

  `cur.path` stays `M.canonical(p) or p`, which works for folders that no longer exist ([contract, Git calls](contracts/dashboard-tree.md#git-calls-read-only)).
- [X] T003 In `lua/specforge/workspaces.lua`, add `M.changed_features(paths)`. From a list of repository-relative paths, it returns the sorted, de-duplicated feature ids `X` of paths `specs/X/<anything>` where `observer.is_feature_dir_name(X)` is true. Other paths are ignored.
- [X] T004 In `lua/specforge/workspaces.lua` `read_repo_co(checkout, registered)`, after the worktree list, when `checkout` is registered and is a worktree path other than `repo.main_checkout`, set `repo.self` (research R3, data model). Use the existing `git()` helper only:
  - `base` = `repo.worktrees[1].branch`, or else `repo.worktrees[1].head`;
  - `git merge-base HEAD <base>`;
  - `git diff --name-only --no-renames <mb> -- specs/`;
  - `git ls-files --others --exclude-standard -- specs/`;
  - `repo.self = { changed = M.changed_features(<both outputs' lines>) }`. On any nonzero exit, use `repo.self = { changed_error = <short stderr or 'git <cmd> failed'> }`.

  Run nothing for the main checkout, and no command that writes.
- [X] T005 In `lua/specforge/dashboard.lua`, change `read_repo(path, on_done)`:
  - remove the `if not herdr_live() then return on_done() end` guard, so `refresh_one` always reads Git after the observation (R1);
  - in `refresh_one`, call `read_repo(path, finish)` whenever the session and membership are still current, not only when `herdr_live()`;
  - update the `S.repos` comment ("read on every refresh");
  - keep `feature_status`, `workspace_text` and `gate` unchanged: they still require `herdr_live()`.

**Checkpoint**: `S.repos[path]` is filled with Herdr stopped, and the existing suites still pass.

## Phase 3: User Story 1 — See each worktree under its project (P1) 🎯 MVP

**Goal**: one entry per repository, with its worktrees nested, each listing only its own, changed or agent-bearing features (FR-001–FR-006, FR-016).
**Independent test**: P1 and P5 in `tests/workspaces.lua`. The `tests/observer.lua` worktree tests are updated.

- [X] T006 [US1] Add P1 to `tests/workspaces.lua`, using `make_repo` and `sh`:
  - main checkout on `main` with `specs/001-a` and `specs/002-b` committed;
  - worktree A, added with `git worktree add -b 003-c`, holding `specs/003-c/spec.md` committed on its branch, an uncommitted edit to `specs/001-a/spec.md` and an untracked `specs/002-b/notes.md`;
  - worktree B on branch `fix-typo` with no spec changes;
  - a separate `git clone` of the main checkout;
  - register all four, then open the dashboard with Herdr stopped.

  Assert:
  - exactly two top-level `project` rows (main and clone);
  - after expanding the main row, `worktree` rows for A and B with ids `'p:' .. path`;
  - A, when expanded, lists `003-c`, plus `001-a` and `002-b` each with `· changed on this branch`, and not the other features;
  - B shows `no feature for this branch`;
  - the main row lists all its features;
  - every worktree row shows its branch.

  Then start the fake Herdr and refresh: the row kinds and ids, and each listed feature, are identical (US1-6).
- [X] T007 [US1] Add P5 to `tests/workspaces.lua`: a registered folder that is a Spec Kit project but not a Git repository is a top-level `project` row, with no nesting, and today's status text. A registered sub-project folder inside a checkout (not a worktree top folder) is also flat.
- [X] T008 [US1] In `lua/specforge/dashboard.lua`, add `local function tree()` (research R2). It returns an ordered list of top entries, each `{ kind = 'repo'|'flat', main, main_registered, members = {path…}, worktrees = {path…}, missing = {…} }`:
  - group the paths in `S.order` whose `S.repos[path]` is a table without `error`, and whose path equals some `repo.worktrees[i].path`, by `repo.common_dir`;
  - `main` = `repo.main_checkout`;
  - linked worktrees are sorted by path;
  - all other registered paths are `flat`;
  - entries are sorted by `main` or path.

  Leave `missing` empty for now (T018).
- [X] T009 [US1] In `lua/specforge/dashboard.lua`, add `local function worktree_features(path, obs)`. It applies research R3 to the observation's features, keeping a feature that matches any of:
  - (a) `f.id == branch`, or `'specs/' .. f.id == w.current`, or `f.reserved`;
  - (b) `f.id` is in `S.repos[path].self.changed`;
  - (c) `#feature_agents(path, f.id) > 0`.

  It returns `list, changed_only_set, note`. `note` is `'changes not computed: ' .. agents.sanitize(self.changed_error)` when the diff failed.
- [X] T010 [US1] Refactor `build()` in `lua/specforge/dashboard.lua`:
  - move today's per-checkout body (constitution line, features loop, artifacts, workspace and agent rows, "Feature unknown") into `local function checkout_body(path, depth, filter)`, where `depth` adds 4 spaces per level to every indent and to the `shift()` of agent marks, and `filter` restricts the features;
  - then loop over `tree()`. A `repo` entry renders the project row per the [contract](contracts/dashboard-tree.md#project-row-main-checkout-depth-0), with the branch from `repo.worktrees[1]` (or `detached`) and the agents text left as `agent_summary`-style for now (T014 replaces it). Its expanded body is `checkout_body(main, 0, nil)` when `main_registered`;
  - then each worktree row (`kind = 'worktree'`, `id = 'p:' .. path`, `path = path`): folder name, branch, path, workspace text. The workspace is the snapshot workspace whose `worktree.checkout_path` is the path, `no workspace`, or `not observed` without Herdr. Its expanded body is `checkout_body(path, 1, worktree_features)`, adding `· changed on this branch` to changed-only feature lines, `no feature for this branch` when empty, and the note;
  - a `flat` entry renders exactly today's project row and body, adding `· <reason>` when `S.repos[path].error`.

  Sanitize every branch, folder and workspace text with `agents.sanitize`.
- [X] T011 [US1] In `lua/specforge/dashboard.lua`, render the synthetic project row when `not main_registered`: `kind = 'project'`, `id = 'p:' .. main`, `path = nil`, `repo_path = members[1]`, with the text `main checkout not registered (a to register)` and no body except its worktrees (R2.4, R6).
- [X] T012 [US1] Update `tests/observer.lua`:
  - US2 "opening from each worktree": the `wt` row is now `  ▸ wt  wt  <path> …` under the expanded `repo` row. Expand `'p:' .. main` before `goto_row('p:' .. base .. '/wt')`. `001-a` is still listed under `wt`, because its uncommitted edit counts as changed;
  - US1 "two git worktrees are separate entries" tests discovery (`res.projects`), not the dashboard, so it stays;
  - in `tests/agents.lua`, A1/A2 (worktree `W` at `.claude/worktrees/w4`): expand `'p:' .. P` before reading `feature_text(W, …)`.

  Give `goto_row` in `tests/observer.lua`, `tests/agents.lua` and `tests/workspaces.lua` a fallback for when the id is not found: set `S.expanded[row.id] = true` for every row whose `kind` is `project`, re-render, and search once more. Fail only after that second search.

**Checkpoint**: P1, P5 and the updated observer and agents checks pass. The dashboard on SpecForge itself shows one `specforge` entry.

## Phase 4: User Story 4 — Everything per folder keeps working (P1)

**Goal**: keys and opening act on the right checkout from nested rows (FR-013, FR-014, R6).
**Independent test**: one added block in P1 (T013) and the existing W/U/A suites.

- [X] T013 [US4] Extend P1 in `tests/workspaces.lua`: with the fake Herdr running, on worktree A:
  - opening `003-c`'s `spec.md` opens `<A>/specs/003-c/spec.md`;
  - `n` on the `worktree` row starts a feature whose worktree appears nested under the main row, as a `worktree` row with id `'p:' .. <new path>`, focused after the start;
  - `x` on the `worktree` row of B, confirmed, removes only B's registration, and the main row and A are still there;
  - the synthetic row: in a second scratch repository, register only its worktree A2. Its top-level row has the main checkout's path and `main checkout not registered (a to register)`. Expanded, it shows no constitution or feature lines of its own, and A2 is nested under it as a `worktree` row (SC-003, edge case "Main checkout not registered"). `x` on the synthetic row says `Select a registered folder to remove` and removes nothing.
- [X] T014 [US4] In `lua/specforge/dashboard.lua`:
  - `M.new_feature` accepts `row.kind == 'worktree'`, and uses `row.path or row.repo_path` as the checkout;
  - `remove_selected` refuses a row without `path` with `Select a registered folder to remove.`;
  - `after_action` / `confirm_start` still expand `'p:' .. focus`, and also expand the new worktree's project row (`'p:' .. repo.main_checkout`), so the focused row is visible;
  - every place that tested `row.kind == 'project'` for "a checkout row" (`move`, `activate`, `current_row` users) also accepts `worktree`.

**Checkpoint**: `tests/offline.sh` passes, including W1–W12, U4–U5 and A1–A12.

## Phase 5: User Story 2 — See at a glance where agents are and which need me (P1)

**Goal**: per-state counts on project and worktree rows and in the header. Only blocked and waiting are styled (FR-009–FR-012, R5). Working was added at dogfooding (FR-011).
**Independent test**: P3 and P4 in `tests/agents.lua`.

- [X] T015 [P] [US2] Add P3 to `tests/agents.lua`, from a fixed fake snapshot:
  - project P (main checkout plus worktree W) with 1 blocked and 1 working agent in P, and 1 working and 1 idle agent in W, where the idle agent has an open 007 waiting item (feed it through `inbox.update` as the waiting suite does);
  - project Q with 1 idle agent;
  - 1 working agent outside.

  Collapse everything and assert:
  - header `6 agents: 1 blocked, 1 waiting, 3 working, 1 idle · 1 outside registered projects` (today's total, outside agent included; the counts add up to 6);
  - P's row ends `agents: 1 blocked, 1 waiting, 2 working`;
  - W's row ends `agents: 1 waiting, 1 working`;
  - Q's row ends `agents: 1 idle`;
  - extmarks in `ui.NS` on those lines cover exactly the `1 blocked` text (`SpecForgeAgentBlocked`) and the `1 waiting` text (`SpecForgeAgentWaiting`), and nothing else on the row;
  - with the Herdr state made uncertain, P's row ends `agents: uncertain` and the header shows no counts.
- [X] T016 [P] [US2] Add P4 to `tests/agents.lua`: in worktree W on branch `004-wt`, an agent whose pane label is `001-a` is listed under W's `001-a` feature (rule (c)), although `001-a` is neither W's feature nor changed. Then stop the fake Herdr and refresh: `001-a` is no longer listed under W, and W's other features and the tree's shape are unchanged (FR-005's exception for rule (c), analysis I1).
- [X] T017 [US2] In `lua/specforge/dashboard.lua`:
  - add `local ROLLUP_ORDER = { 'blocked', 'waiting', 'working', 'idle', 'done', 'starting', 'unknown', 'ended' }`;
  - add `local function rollup(paths, extra)`. It returns `text, marks` (marks relative to the text start). For every agent in `S.agents.by_feature[p]` and `S.agents.unknown[p]` for p in `paths`, and every view in the optional list `extra`, it counts `'waiting'` when `inbox.items()` has a waiting item (`kind == 'waiting'`) for `v.pane_id`, else `v.state`. It joins the non-zero counts as `<n> <state>` with `, `. It returns `none` when there are none, and 008's `agent_summary` word (`connecting…`, `Herdr unavailable`, `Herdr incompatible`, `uncertain`) when `not herdr_observed()` or `rows_uncertain()`. Marks: `ui.state_group('blocked')` over `<n> blocked`, and `ui.state_group('waiting')` over `<n> waiting`;
  - append `· agents: <rollup>` to project rows (main plus worktrees), worktree rows (that worktree only) and flat rows (that folder), shifting the marks;
  - in `herdr_line()`, while live and certain, use `rollup(S.order, S.agents.outside_views)`, so the counts add up to today's total `a.total`, which is kept as the number. Format `%d agent%s` from `a.total`, plus `: <counts>` when there are any, then today's outside suffix. Return the marks too, so `build()` can apply them to the header line.

**Checkpoint**: P3 and P4 pass, and U1 (008 styles) still passes.

## Phase 6: User Story 3 — See a removed worktree where it belonged (P2)

**Goal**: a missing worktree is shown under its project with the removal hints (FR-007, FR-008, R4).
**Independent test**: P2 in `tests/workspaces.lua`.

- [X] T018 [US3] Create `lua/specforge/layout.lua`:
  - `M.file()` = `vim.fn.stdpath('state') .. '/specforge/layout/v1.json'`;
  - `M.load()` returns the `entries` table, or `{}` on a missing, oversized (> 256 KiB), unparsable or wrong-schema file (`schema_version ~= 1`, entries not a table of `{ common_dir = string, main_checkout = string, branch = string|nil }`). It never raises;
  - `M.update(entries, registered_set)` drops keys not in `registered_set`, and writes only when the encoded result differs from the last load or write. It writes `{ "schema_version": 1, "entries": … }` atomically with `registry.ensure_dir`, a temp file opened with `O_EXCL`, `fs_write`, `fs_fsync` and `fs_rename`, following `registry.add`. It returns `true` or `nil, err`.

  It holds paths and branch names only (data model).
- [X] T019 [US3] In `lua/specforge/dashboard.lua`:
  - load the cache once in `M.open` into `S.layout`;
  - after each successful `read_repo` of a path, set `S.layout[path] = { common_dir, main_checkout, branch = <this path's worktree branch> }` and call `layout.update(S.layout, S.members)` (errors are ignored: the cache only places missing rows);
  - reset `S.layout` in `M._reset`.
- [X] T020 [US3] In `lua/specforge/dashboard.lua` `tree()`, before grouping, mark a path in `S.order` as **missing** when `vim.uv.fs_stat(path)` is nil. Place it (R4):
  - in the group whose some member's `repo.worktrees` has an entry with this path; there, `git_record = entry.prunable`, `branch = entry.branch`;
  - else in the group whose `common_dir == S.layout[path].common_dir`, with `branch` from the cache;
  - else as a top-level `missing` entry.

  A missing path is never a `flat` entry and never produces an `UNAVAILABLE` project row.
- [X] T021 [US3] In `lua/specforge/dashboard.lua` `build()`, render each missing path (`kind = 'missing'`, `id = 'm:' .. path`, `path = path`) at depth 4 under its project, or at depth 0 when it has none, per the [contract](contracts/dashboard-tree.md#missing-worktree-row-depth-4-or-0-when-no-project-is-known):
  - `✗ <folder>  <branch | branch unknown>  <path>  missing — x removes it from SpecForge`;
  - plus `· Git still lists it: run git worktree prune in <main>` when `git_record`.

  In `remove_selected`, accept `missing` rows. The prompt and messages stay as they are.
- [X] T022 [US3] Add P2 to `tests/workspaces.lua`:
  - (1) register main plus worktree C, refresh, then `rm -rf` C's folder and refresh: C is a `missing` row under main, with the prune hint, and there is no top-level row for C;
  - (2) run `git worktree prune` in main and refresh: C is still under main (from the cache), without the prune hint;
  - (3) delete the cache file and reopen the dashboard: C is a top-level `missing` row;
  - (4) press `x` on it and confirm: only C's registration is gone; `git worktree list` and the branches are unchanged (compare with `branches(R)` before and after).

**Checkpoint**: P2 passes. A missing worktree never shows as UNAVAILABLE when its project is known.

## Phase 7: Polish & cross-cutting

- [X] T023 [P] Update the comment headers in `lua/specforge/dashboard.lua` (tree, ids, roll-up) and `lua/specforge/workspaces.lua` (`self`, the new parsed lines). Each cites the 010 FR or research R item it implements.
- [X] T024 Run `tests/offline.sh`. All six suites pass. Check that `workspaces._git_calls` in P1 and P2 contains only `rev-parse`, `worktree list`, `for-each-ref`, `symbolic-ref`, `merge-base`, `diff --name-only`, `ls-files` and, inside actions only, 005's own calls (FR-005, SC-004).
- [X] T025 Run `tests/herdr_live.sh` unchanged (no new Herdr call).
- [ ] T026 Dogfood with the maintainer per [quickstart](quickstart.md) steps 1–6 (SC-001, SC-002, SC-005, US1-6, US3, US4). Record the results in `specs/010-ux-improvements-part-two/verification.md`, then Review 1 and Review 2 (two at most).

## Dependencies

- Setup (T001) is independent.
- Foundational (T002–T005) blocks every story.
- US1 (T006–T012) blocks US4 (T013–T014) and US3 (T018–T022), which need the tree.
- US2 (T015–T017) needs the tree's rows (T010) for the project and worktree texts. Its header part depends only on T005.
- US3 needs T008 and T010.
- Polish comes last.

Order: T001 → T002–T005 → T006–T012 → T013–T014 → T015–T017 → T018–T022 → T023–T026.

## Parallel opportunities

- T001 runs in parallel with Phase 2.
- T002 and T003 touch one file but different functions. Run them in sequence, as they are small.
- T015 and T016 (tests in `tests/agents.lua`) can be written while T017 is implemented. T018 (`layout.lua`, a new file) can be written in parallel with Phase 5.
- T023 runs in parallel with T024 and T025.

## Implementation strategy

- **MVP**: Phases 1–4 (tree plus unchanged keys). This alone fixes the duplicated feature lists and the misplaced agents (dogfooding complaints 1, 2 and 4).
- **Then**: US2 (roll-up), which answers complaint 5.
- **Then**: US3 (missing rows), which answers complaint 3.
- Each phase ends with `tests/offline.sh` green. Dogfooding and the two reviews come once, at the end (maintainer preference).

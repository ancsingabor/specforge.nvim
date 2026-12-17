---
description: "Task list for 015: find the project from the focused pane's folder"
---

# Tasks: Find the Project from the Focused Pane's Folder

**Input**: Design documents from `specs/015-specforge-pane-revinements/`: [plan](plan.md), [spec](spec.md), [research](research.md), [data model](data-model.md), [contract changes](contracts/tui-plugin.md), [validation guide](quickstart.md).

**Tests**: Q-live-015 in `tests/herdr_live.lua` is the boundary check that Constitution VI and VIII require (research R6). It is written in each story's phase, after that story's code. No offline suite changes, because SpecForge's core Lua does not change.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no unfinished dependency).
- **[Story]**: US1 to US4, as in spec.md.

---

## Phase 1: Setup

- [X] T001 In `herdr-plugin/herdr-plugin.toml`, raise `version` from `0.1.0` to `0.2.0`. Add a second `[[panes]]` block after `dashboard`, as contracts/tui-plugin.md "Manifest" gives it: `id = "message"`, `title = "SpecForge"`, `placement = "popup"`, `width = 64`, `height = 7`, `command = ["sh", "-c", "exec sh \"$HERDR_PLUGIN_ROOT/bin/message\""]`. Add a one-line comment saying that pane commands run in the pane's cwd, so the path uses `$HERDR_PLUGIN_ROOT` (014 R1). Check with `herdr plugin link herdr-plugin` under an isolated HOME (or wait for T003) that the link reports no warnings.

---

## Phase 2: Foundational (the Q-live-015 scaffold, needed by every story's check)

- [X] T002 In `tests/herdr_live.lua`, make Q-live-014's `invoke(ws, n)` return the finished log entries (the `log` tables it already waits for, in order), so later checks can read their `stdout`. Q-live-014's callers ignore the return value, so they do not change.
- [X] T003 In `tests/herdr_live.lua`, add a `Q-live-015` block inside Q-live-014's `do … end` scope, after step 8 (the restart) and **before** step 9 (the unlink), so it reuses `invoke`, `json`, `new_repo`, `worktree`, `sf_in`, `one_tab`, `main_ws`, `snapshot` and the registered `repoA` and unregistered `repoB`. Give it a header comment naming Feature 015 and contracts/tui-plugin.md. Add these helpers:
  - `plain_ws(name)`: makes the folder `LIVE_TMP/<name>` (no Git) and a workspace there with `--no-focus`. Returns the workspace ID and its first pane's ID.
  - `stale_cd(pane, reported, dir)`: sends `printf '\033]7;file://localhost<reported>\007'` and Enter, then `cd <dir>` and Enter, with `herdr pane send-text` and `herdr pane send-keys`. Waits until the snapshot pane's `foreground_cwd` resolves to `dir` and its `cwd` still resolves to `reported`. This reproduces research R2.
  End the block with `io.stdout:write('herdr_live: Q-live-015 ok\n')`. Update the header comments of `tests/herdr_live.lua` and `tests/herdr_live.sh` to name Q-live-015.

**Checkpoint**: `sh tests/herdr_live.sh` still passes Q-live-005 to Q-live-014, with an empty Q-live-015.

---

## Phase 3: User Story 1 — Open SpecForge from a project folder inside a general workspace (P1) 🎯 MVP

**Goal**: in a non-Git workspace, a pane that has `cd`'d into a project opens that project's SpecForge tab.

**Independent test**: Q-live-015 cases 1, 2 and 4 (quickstart.md §1).

- [X] T004 [US1] In `herdr-plugin/lua/open.lua`, replace the root block in `run()` (from `local focused_ws, focused_cwd = …` to the `if not root then … end` after `root_from_git`) with a function `find_root(ctx, workspaces, panes)`. It returns `root, source, folder`, or `nil, tried` when nothing gives a root. It follows contracts/tui-plugin.md "Step 3" and data-model.md "Root candidate":
  - Build the candidates in this order:
    1. `worktree.repo_root` from `ctx.worktree`, or else from the focused workspace in the snapshot (014's code). Source `workspace`. If it does not resolve with `real()`, stop with `'The main checkout ' .. raw .. ' is missing'`, as today.
    2. `ctx.workspace_cwd`, source `workspace`.
    3. The `foreground_cwd` of the snapshot pane whose `pane_id == ctx.focused_pane_id`, source `pane`.
    4. `ctx.focused_pane_cwd`, source `pane`.
  - For candidates 2 to 4: resolve the folder with `real()`. If it is `nil`, record `missing`. If its resolved folder was already tried, skip it. Otherwise call `root_from_git(folder)`; on `nil`, record `not in Git`. The first root wins.
  - Keep `type(x) == 'string'` checks on every context and snapshot field (they are untrusted, FR-005).
  - In `run()`: if `ctx.workspace_id` is not a string, stop with `'Open SpecForge from a Herdr workspace'`. If `find_root` gives no root, stop with `'Open SpecForge from a folder inside a Git repository'`, and remove the old `need_repo` text.
  - The snapshot is read before `find_root`, so this adds no Herdr call.
- [X] T005 [US1] In `herdr-plugin/lua/open.lua`, for an **unregistered** repository, set the starting folder `cwd` to the winning candidate's `folder` instead of `focused_cwd` (FR-004, data-model.md "Project": "for an unregistered repository, the winning candidate's `folder`, where the new tab starts"). For a registered project, `cwd` stays `root`. Nothing else after the root changes: `registered`, `is_main`, workspace creation, `show`, the leftover handling, `panes.json` and the lock stay as in 014 (FR-003).
- [X] T006 [US1] In the Q-live-015 block of `tests/herdr_live.lua`, add:
  - **Case 1** (US1, SC-001): close repoA's SpecForge tab if one is open (as step 4 does). `plain_ws('q015-general')`, then `stale_cd(pane, <the plain folder>, repoA)`. Focus that pane's workspace and `invoke` it. `one_tab(main_ws(repoA), 'case 1')`, and check that the focused workspace is now repoA's main workspace. Invoke again: still one tab (the tab is reused).
  - **Case 2** (FR-004): in a new plain workspace, `stale_cd` into `repoB`. Invoke it. Exactly one SpecForge pane is in **that** workspace, and its snapshot `cwd` resolves to `repoB`. The number of workspaces is unchanged, and `main_ws(repoB)` has no SpecForge pane.
  - **Case 4** (US1 scenario 3): in a new plain workspace, `stale_cd` into `LIVE_TMP/repoA-001` (the linked worktree, which must exist after step 8: use the restored `wA1r`'s folder). Invoke it. `one_tab(main_ws(repoA), 'case 4')`.

**Checkpoint**: Q-live-015 cases 1, 2 and 4 pass, and Q-live-014 is still green.

---

## Phase 4: User Story 2 — Existing workspaces behave as before (P1)

**Goal**: when the workspace's folder is in Git, it decides, whatever the pane's folder is (FR-002).

**Independent test**: Q-live-015 case 3, plus an unchanged Q-live-014.

- [X] T007 [US2] In the Q-live-015 block of `tests/herdr_live.lua`, add **case 3** (US2, FR-002, SC-002). It must be decided by candidate 2 (`workspace_cwd`), not candidate 1, so use a registered repository **without** a linked worktree (Herdr then gives the workspace no worktree record, 014 R4):
  - `repoC = new_repo('repoC')`, and register it as Q-live-014 registers repoA: `assert(require('specforge.registry').add(repoC))`.
  - Create a workspace with `--cwd repoC`. Check in the snapshot that it has no `worktree` field; if it has one, `die`, because the case would not test candidate 2.
  - In its first pane, `stale_cd(pane, repoC, repoB)`: the recorded folder, and so `workspace_cwd`, stays repoC, and the foreground folder is repoB.
  - Invoke it: the result is repoC's SpecForge tab (`one_tab(<that workspace>, 'case 3')`, because the workspace is repoC's main checkout), and no SpecForge pane appears for repoB.
  This proves the order in T004 (candidate 2 before candidate 3).
- [X] T008 [US2] Re-run `sh tests/herdr_live.sh` and confirm that every Q-live-014 step (1 to 9) passes unchanged with the new `open.lua`. Step 6, "Outside Git: nothing is created", must still pass with the popup from Phase 5, which adds no pane or tab (research R4).

**Checkpoint**: US1 and US2 together are the reported fix, without the visible message.

---

## Phase 5: User Story 3 — A visible message when there is no project to open (P2)

**Goal**: every stop with a message is shown as a notification and in a popup that closes on any key (FR-006, FR-007).

**Independent test**: Q-live-015 case 5 (automated), and quickstart.md §2 step 3 (dogfooding: the look and the any-key close).

- [X] T009 [P] [US3] Create `herdr-plugin/bin/message` in POSIX `sh`, following contracts/tui-plugin.md "`bin/message`":
  1. Take the message from `SPECFORGE_MESSAGE`, with a short default if it is empty.
  2. Remove control characters with `tr -d '\000-\010\013-\037\177'` (FR-005, Constitution V).
  3. Print `SpecForge`, a blank line, the message and `Press any key to close`.
  4. Save the terminal settings with `stty -g`. Set `stty -icanon -echo min 1`, read one byte with `dd bs=1 count=1 2>/dev/null`, restore the settings and exit 0. Use a `trap` so the settings are restored on a signal too.
  It reads and writes no file and needs no Neovim.
- [X] T010 [US3] In `herdr-plugin/lua/open.lua`, replace `notify(body)` with `show(body)`. To avoid a name clash, rename today's local `show(p)`, which focuses a tab, to `show_tab(p)`. `show(body)` follows contracts/tui-plugin.md "Stop":
  1. Run `herdr notification show SpecForge --body <body>` through `herdr()`. If the result has `shown == false`, log `notification not shown: <reason>`.
  2. Run `herdr plugin pane open --plugin specforge --entrypoint message --env SPECFORGE_MESSAGE=<body>` through `herdr()`. Log `popup ok`, or `popup failed: <code>`. Do nothing more after a failure.
  Use `show()` everywhere `notify()` is used today: the stop handler at the end, the missing `HERDR_PLUGIN_STATE_DIR` case and the old-Neovim check at the top. The old-Neovim check runs before `vim.system` can be relied on, so give it its own two `vim.fn.system` calls in the same order.
- [X] T011 [US3] In `herdr-plugin/bin/open`, in the missing-Neovim branch, after the existing notification, run `"${HERDR_BIN_PATH:-herdr}" plugin pane open --plugin specforge --entrypoint message --env "SPECFORGE_MESSAGE=SpecForge needs Neovim 0.10 or newer" >/dev/null 2>&1 || true`.
- [X] T012 [US3] In the Q-live-015 block of `tests/herdr_live.lua`, add **case 5** (US3, FR-006, SC-004): in a new plain workspace, `stale_cd` into another plain folder (`LIVE_TMP/q015-elsewhere`, not in Git). Take a snapshot, invoke it, then take another. The numbers of workspaces, tabs and panes are unchanged. The log's `stdout` (from T002) contains `stopped: Open SpecForge from a folder inside a Git repository`, `notification not shown: disabled` (the isolated HOME has no `[ui.toast]`, research R3) and `popup ok`. The popup has no pane ID, so keys cannot be sent to it. Instead, check that it is still open and waiting for a key: a second `herdr plugin pane open --plugin specforge --entrypoint message` must answer `ui_busy`. Leave the popup open, since it blocks nothing that the later steps use. Herdr closes it when the test server stops. The any-key close is checked at dogfooding (SC-003).

**Checkpoint**: a press outside Git shows the popup and logs why.

---

## Phase 6: User Story 4 — The log says where the project came from (P3)

**Goal**: every root found is logged with its source, and a miss lists what was tried (FR-008).

**Independent test**: the log assertions added to Q-live-015 cases 1, 3 and 5.

- [X] T013 [US4] In `herdr-plugin/lua/open.lua`, change the line `log('focused', focused_ws, 'root', root, 'registered', is_registered)` to `log('focused', focused_ws, 'root', root, 'source', source, 'registered', is_registered)`. Before stopping on no root, log one line `no root: <source> <folder> (<reason>), …` from `find_root`'s `tried` list, in the order tried. `<reason>` is `not in Git` or `missing`, and a missing field is shown as `-` (contracts/tui-plugin.md "Log lines").
- [X] T014 [US4] In `tests/herdr_live.lua`, add log assertions to Q-live-015, using the entries `invoke` returns (T002): case 1's `stdout` contains `source pane`; case 3's contains `source workspace` and `root <repoC>`; case 5's contains `no root:` with both the plain workspace's folder and the other folder, each followed by `(not in Git)`.

**Checkpoint**: all five Q-live-015 cases pass, with their log lines.

---

## Phase 7: Polish and verification

- [X] T015 [P] Update `herdr-plugin/README.md` (FR-009, contracts/tui-plugin.md "The plugin's effects"):
  - "What it does": add that the key finds the project from the workspace's folder, or, when that is not in Git, from the folder of the pane you are in. When both are in Git, the workspace's folder wins.
  - Replace "Outside a Git repository: a notification says so" with: a small popup says so and closes on any key. Herdr's notification is sent too, but Herdr shows notifications only with `[ui.toast] delivery` set (it is `"off"` by default).
  - "Every command": add `sh bin/message` (in the popup), and `stty`, `dd` and `tr` (inside it). Note that `herdr plugin pane open` also opens the message popup. Extend the `git rev-parse` line with "and in the focused pane's folder".
  - "Limitations": a pane folder that Herdr recorded from an old report can still win when it is inside another Git repository (plan Risks). The log shows `source workspace` then.
- [ ] T016 Run `sh tests/offline.sh` (unchanged, green) and `sh tests/herdr_live.sh` (Q-live-005 to Q-live-015) on a clean checkout of the tested commit. Create `specs/015-specforge-pane-revinements/verification.md` with the commit, the results, and each FR and SC mapped to its check, as quickstart.md's table does (Constitution VI). Mark SC-003 and SC-005 as dogfooding checks.
- [ ] T017 Dogfooding with the maintainer (quickstart.md §2, steps 1–4): relink the plugin from this worktree in the maintainer's Herdr, run the four steps and record the results and any finding in `verification.md`.
- [ ] T018 Review 1, then Review 2, by independent agents, at most two reviews (Constitution VI). Record them in `verification.md`. The maintainer accepts or rejects the slice.

---

## Dependencies and execution order

- T001 → T002 → T003 → US1 (T004 → T005 → T006) → US2 (T007 → T008).
- US3: T009 can start after T001, in parallel with US1. T010 needs T004, because both edit `open.lua`. T011 needs T009. T012 needs T003 and T010.
- US4: T013 needs T004 and T010 (`open.lua`). T014 needs T006, T007 and T012.
- Polish: T015 can start after T001. T016 needs all tasks before it. T017 needs T016, and T018 needs T017.

`herdr-plugin/lua/open.lua` is edited by T004, T005, T010 and T013, and `tests/herdr_live.lua` by T002, T003, T006, T007, T012 and T014. Do them in ID order.

## Parallel opportunities

- After T001: T009 (`bin/message`) and T015 (README) touch their own files, so they can run alongside US1.
- T011 (`bin/open`) can run with T010 once T009 is done.

## Implementation strategy

1. **MVP**: Phases 1–3 (T001–T006). A pane in a project inside a general workspace opens the project's tab, which is the reported bug.
2. **Then**: US2 (T007–T008) proves that existing workspaces are unchanged, and US3 (T009–T012) makes stops visible.
3. **Then**: US4's log (T013–T014), the README, verification, dogfooding and at most two reviews.

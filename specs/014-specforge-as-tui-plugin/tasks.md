---
description: "Tasks for 014: SpecForge as a Herdr TUI Plugin"
---

# Tasks: SpecForge as a Herdr TUI Plugin

**Input**: Design documents in `specs/014-specforge-as-tui-plugin/`. They are [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/tui-plugin.md](contracts/tui-plugin.md) and [quickstart.md](quickstart.md).

**Tests**: There is one automated live check, Q-live-014, plus the 012 regression and dogfooding (quickstart.md, Constitution VI). SpecForge's Lua core does not change, so there are no offline suite changes (plan, R7).

**Organization**: tasks are grouped by user story. Never run anything against the maintainer's own Herdr session or plugin registry. Use `tests/herdr_live.sh` (FR-013).

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependency on unfinished tasks)
- **[Story]**: US1–US3 from spec.md

---

## Phase 1: Setup

- [X] T001 Create the folder `herdr-plugin/` with `herdr-plugin/bin/` and `herdr-plugin/lua/` at the repository root, next to the untouched `herdr-app/` (FR-001, R10).

---

## Phase 2: Foundational (the manifest, needed by every story)

- [X] T002 Write `herdr-plugin/herdr-plugin.toml` as contracts/tui-plugin.md, "Manifest", specifies:
  - `id = "specforge"`, `name = "SpecForge"`, `version = "0.1.0"`, `min_herdr_version = "0.9.5"` and `platforms = ["macos"]`.
  - A one-line `description`.
  - One `[[actions]]`: `id = "open"`, `title = "Open SpecForge"`, `contexts = ["workspace"]`, `command = ["sh", "bin/open"]`. Actions run in the plugin folder.
  - One `[[panes]]`: `id = "dashboard"`, `title = "SpecForge"`, `placement = "tab"`, with a `command` that runs `nvim -c "if exists(':SpecForge') == 2 | SpecForge | else | echo 'SpecForge is not installed in this Neovim: see herdr-plugin/README.md' | endif"`. Pane commands run in the pane's `--cwd`, so this command must not depend on the plugin folder (R1, R6).

  Leave out `[[build]]`, `[[startup]]`, `[[events]]`, `[[link_handlers]]` and `[[keys.command]]` (R5).

**Checkpoint**: `herdr plugin link herdr-plugin` under an isolated HOME reports `plugin_linked` with no `warnings`.

---

## Phase 3: User Story 1 — Open SpecForge from the Herdr TUI with one key (P1) 🎯 MVP

**Goal**: one key shows the project's single SpecForge tab, in the main checkout's workspace. It reopens the same Neovim session, and SpecForge works unchanged inside the tab.

**Independent Test**: Q-live-014 (quickstart.md), then the dogfooding steps 2–4.

- [X] T003 [US1] Write `herdr-plugin/bin/open` in POSIX `sh`:
  - If `command -v nvim` fails, run `"${HERDR_BIN_PATH:-herdr}" notification show SpecForge --body "SpecForge needs Neovim 0.10 or newer"` and exit 0.
  - Otherwise `exec nvim --clean --headless -l "$HERDR_PLUGIN_ROOT/lua/open.lua"`.
  - Make the file executable (R6, FR-008).
- [X] T004 [US1] Write `herdr-plugin/lua/open.lua`, the action script (contracts/tui-plugin.md, steps 2–7, and data-model.md). Use `vim.system` with `$HERDR_BIN_PATH` for every Herdr call, and `vim.json.decode` for the results. It must:
  - **Lock**: create `$HERDR_PLUGIN_STATE_DIR/open.lock` with `vim.uv.fs_mkdir`. If the lock already exists and is less than 10 s old, exit silently. If it is older ("A lock older than 10 s counts as stale and is removed"), remove it and take it. Always remove the lock on exit, including on errors (wrap the body in `pcall`).
  - **Read** `HERDR_PLUGIN_CONTEXT_JSON` (`workspace_id`, `workspace_cwd`) and `herdr api snapshot`. Take `workspaces` and `panes` from `result.snapshot`, or from `result` when there is no `snapshot` key.
  - **Find the project root** (R4):
    - Use the focused workspace's `worktree.repo_root`.
    - Otherwise run `git -C <workspace_cwd> rev-parse --path-format=absolute --git-common-dir` and take the parent of the result.
    - Resolve every path with `vim.uv.fs_realpath` before comparing, because `/tmp` and `/private/tmp` both occur.
    - If there is no workspace, no cwd or no Git repository, notify "SpecForge needs a workspace in a Git repository" and stop.
    - If the root does not exist, notify "The main checkout <root> is missing" and stop.
  - **Check registration**: the root is registered when `vim.fn.stdpath('state') .. '/specforge/projects/' .. vim.fn.sha256(root) .. '.json'` exists, and its decoded `path` field equals the root, as `registry.lua` validates it (`M.has`, around line 93). The root must be canonical, as `lua/specforge/registry.lua` computes it; check its `M.key` and its path canonicalisation, and match them exactly. If the root is **not registered**, the target workspace is the focused one (`workspace_id` from the context), and the cwd is `workspace_cwd`. Skip the next step: never create or focus another workspace (FR-009, Constitution V).
  - **Find the main workspace** (registered projects only): the workspace whose `worktree.checkout_path` resolves to the root and whose `worktree.is_linked_worktree` is false. If there is none, run `herdr workspace create --cwd <root> --label <basename of root> --focus` and use the returned `workspace.workspace_id`. Never label it with SpecForge's feature token (005 FR-010).
  - **Focus the existing tab**: for each snapshot pane with `workspace_id` = the target workspace and `label` = `SpecForge`, run `herdr plugin pane focus <pane_id>`. Stop at the first result whose `plugin_pane.plugin_id` is `specforge` and whose `entrypoint` is `dashboard` (R3, G1, G2). If the answer is `plugin_pane_not_found`, the pane is a leftover restored after a restart (R12). Close it with `herdr tab close <tab_id>`, but only when its tab is labelled `SpecForge` and holds exactly one pane. Leave any other pane alone.
  - **Otherwise open a new tab**: run `herdr plugin pane open --plugin specforge --entrypoint dashboard --placement tab --workspace <target ws> --cwd <root, or workspace_cwd if unregistered> --focus`, then `herdr tab rename <plugin_pane.pane.tab_id> SpecForge` (R2).
  - **On any Herdr error**, notify with the error code and stop. Use only IDs, paths and labels from Herdr's output, which is untrusted (Constitution V).
- [X] T005 [US1] Add Q-live-014 to `tests/herdr_live.lua`, after Q-live-012, following the existing `call`, `sh`, `wait` and `find_ws` helpers. Set it up with a throwaway Git repository `repoA` (one empty commit) and a linked worktree `repoA-001` made with `herdr worktree create`, then:
  - link `herdr-plugin`, and check `plugin_linked` with no `warnings`;
  - invoke `specforge.open` with `herdr plugin action invoke` while `repoA-001` is focused. Check that focus moves to `repoA`'s workspace and that one tab is labelled `SpecForge` there, holding a plugin pane;
  - invoke it again and check that the pane ID and its process are the same and that there is still one tab (G1, G2);
  - start two invokes at once and check that there is exactly one SpecForge tab (the R3 lock);
  - close `repoA`'s workspace, invoke, and check that the workspace is recreated with one SpecForge tab;
  - invoke from a workspace in a non-Git temporary folder, and check that no tab or workspace is created (FR-009);
  - write the registry record for `repoA` into the isolated HOME's `stdpath('state')`, the same way `lua/specforge/registry.lua` does. The steps above need it. Then make a second Git repository `repoB` with no record and a linked worktree `repoB-001`. Invoke from `repoB-001`: the SpecForge tab opens in `repoB-001`'s own workspace, and no workspace for `repoB` is created (FR-009, I3);
  - stop the isolated `herdr server`, start it again with the same HOME, and invoke from `repoA-001`. The restored leftover SpecForge tab is closed, and `repoA`'s workspace has exactly one SpecForge tab, holding a live plugin pane (R12);
  - check that the pane stays open with the "not installed" message, because the isolated HOME has no SpecForge (FR-008).

  Plugin actions run asynchronously, so poll the snapshot with `wait` after each invoke.
- [X] T006 [US1] Update `tests/herdr_live.sh` for Q-live-014. Pass the repository path to the Lua side if needed, and extend the header comment with Q-live-014. Keep the isolated HOME and `XDG_*`. Plugins register globally for the user, so make sure the temporary HOME's `plugins.json` is the only one touched. Run `sh tests/herdr_live.sh`: Q-live-005 to Q-live-014 must pass.

**Checkpoint**: Q-live-014 passes. US1 works with `herdr plugin action invoke specforge.open`.

---

## Phase 4: User Story 2 — Install, update and remove with Herdr's own commands (P1)

**Goal**: install, link, update and remove the plugin with Herdr's commands only. The developer binds the key in their own config, and the plugin never edits it.

**Independent Test**: the key block reloads with `status: applied`. Unlinking leaves `plugins.json` and `config.toml` as they were. The GitHub install is checked in dogfooding.

- [X] T007 [P] [US2] Write `herdr-plugin/README.md`, keeping it short:
  - **Install**: `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin`. For development: `herdr plugin link <checkout>/herdr-plugin`. Also show update and uninstall.
  - **Prerequisites**: the Herdr TUI 0.9.5 or newer, Neovim 0.10 or newer, and SpecForge installed in that Neovim.
  - **The key block** from contracts/tui-plugin.md, with `herdr server reload-config`. If `prefix+f` is taken, choose another key in the same block.
  - **What it does**: one SpecForge tab per project, in the main checkout's workspace. A second press goes back to the same session. `:q` closes the tab.
  - **Every command the plugin runs** (the list in contracts/tui-plugin.md, "The plugin's effects"), and a note that it uses no network (FR-010).
  - **Limitations**: a renamed SpecForge pane opens a second tab; remote sessions are not checked (R9); macOS only.
- [X] T008 [US2] Extend Q-live-014 in `tests/herdr_live.lua`:
  - Before linking, copy `plugins.json` (if present) and `config.toml`.
  - Append the README's key block to `config.toml`, run `herdr server reload-config` and check `status: applied` with no diagnostics (FR-004).
  - At the end, remove the block, run `herdr plugin unlink specforge`, and check that both files equal the copies (SC-003).

**Checkpoint**: the US2 part of Q-live-014 passes.

---

## Phase 5: User Story 3 — Listed in Herdr's plugin marketplace (P2)

**Goal**: the repository meets the marketplace's rules. The 012 mod and its gallery listing are unchanged.

**Independent Test**: the listing checklist in quickstart.md. `git diff main -- herdr-app/` is empty.

- [X] T009 [P] [US3] Add a section "Using SpecForge with Herdr" to the root `README.md` (FR-014):
  - **The Herdr TUI** → the plugin (full integration: agent view, inbox, answering, judge, workspaces), with a link to `herdr-plugin/README.md`.
  - **The Herdr app** → the mod (agents read-only), with a link to `herdr-app/RECIPE.md`.

  Say which to choose for which front end. Do not edit anything under `herdr-app/` (FR-011).
- [X] T010 [P] [US3] Update `VISION.md` (FR-015):
  - Add `- 014: SpecForge as a Herdr TUI Plugin — a Herdr TUI plugin (marketplace topic \`herdr-plugin\`) that opens SpecForge's Neovim dashboard in one tab per project; the app mod (012) stays.`
  - Renumber Evidence Hooks & Completion Gate to 015.
  - In the paragraph that says the Herdr TUI is the full local integration, add that it is reachable through the plugin.
- [X] T011 [US3] Run the 012 regression and record the results in `specs/014-specforge-as-tui-plugin/verification.md`:
  - `git diff main -- herdr-app/` must be empty.
  - Q-live-012 must still pass in `sh tests/herdr_live.sh` (SC-005).
  - Record the listing checklist items that can be checked before the merge (the manifest fields parse, the README install line).
  - Mark the `herdr-plugin` topic as waiting for acceptance (FR-012).

---

## Phase 6: Polish and verification

- [X] T012 Run `sh tests/offline.sh` (it must be unchanged and green) and `sh tests/herdr_live.sh` (Q-live-005 to Q-live-014) on a clean checkout of the tested commit. Record the commit, the results and the design notes in `specs/014-specforge-as-tui-plugin/verification.md`, with requirement IDs mapped to the checks as quickstart.md does (Constitution VI).
- [X] T013 Dogfooding with the maintainer, together (quickstart.md, "Dogfooding", steps 1–6; SC-002, SC-004, SC-007):
  1. Link the plugin from this worktree, add the key block and reload.
  2. Press `prefix+f` 10 times across tabs and workspaces of SpecForge or sf-dogfood.
  3. Start a feature with `n` and answer one inbox item from the tab.
  4. Quit with `:q`.
  5. Install from GitHub, then update and uninstall it. The maintainer picks the source: a pushed feature branch with `--ref`, or `main` after the merge.

  Record the verdicts in `verification.md`. Explain each Herdr step to the maintainer as it happens.
- [X] T014 Review 1, then Review 2: independent agents, at most two reviews, as the constitution requires. Record them in `verification.md`. After the maintainer accepts the slice and it is merged, add the GitHub topic `herdr-plugin` to `ancsingabor/specforge.nvim`, with the maintainer's go-ahead. Then confirm that the marketplace card appears (SC-006).

---

## Dependencies and execution order

- T001 → T002 → US1 (T003 → T004 → T005 → T006). US1 is the MVP.
- US2: T007 can start after T002, in parallel with US1. T008 needs T005 and T006.
- US3: T009 and T010 can start at any time and run in parallel. T011 needs T006.
- Polish: T012 needs all of the above. T013 needs T012. T014 needs T013.

## Parallel opportunities

- After T002: T003/T004 (US1) and T007 (US2 README) and T009/T010 (US3 docs) touch different files.
- T009 and T010 run together.

## Implementation strategy

1. **MVP**: Phases 1–3 (T001–T006). One action invoke shows the project's single SpecForge tab, and Q-live-014 proves it.
2. **Then**: US2 (the README, key block and unlink check), then US3 (the root README, VISION and the 012 regression).
3. **Then**: verification, dogfooding, and the two reviews. The marketplace topic is added only after acceptance.

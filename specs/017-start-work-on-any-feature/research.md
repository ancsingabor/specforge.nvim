# Research: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · **Date** 2026-12-20 · [Specification](spec.md) · [Plan](plan.md)

Each item gives the decision, the reason and the alternatives considered. "Code reading" means the current `main` (c31268b). "Schema" means `herdr api schema --json` of the installed Herdr 0.9.5 (protocol 22).

## R1. Where the worktree list already comes from (FR-001, FR-002)

**Finding (code reading).** Since 010 the dashboard reads Git for every registered checkout on every refresh: `dashboard.lua` `read_repo()` → `workspaces.read_repo()` → `read_repo_co()`, which runs `git rev-parse --git-common-dir`, `git worktree list --porcelain`, `for-each-ref` and `symbolic-ref`, all read-only (`git -c core.fsmonitor=false`, `GIT_OPTIONAL_LOCKS=0`). The parsed list (`repo.worktrees`, each `{path, branch, head, detached, prunable, bare}`) is kept in `S.repos[path]`, and `tree()` groups registered folders by `repo.common_dir`. So every registered project's full worktree list is already in memory; only the registered ones are shown.

**Decision.** No new Git call. A new pure function, `unregistered(group)`, takes a `repo` group from `tree()` and returns the linked worktrees in `group.repo.worktrees` that are not in `S.members`, not the main checkout, not `bare`, not `prunable`, and whose folder exists. These are the *candidates*. Which of them are shown is decided by R2.

**Alternatives.** Run `git worktree list` again for the new rows: duplicate work. Walk `.worktrees` folders: reads outside Git's list and breaks the constitution's approved-folders rule (P2 was exactly this manual `d`).

## R2. What "holds a Spec Kit feature" means for a worktree (FR-001, FR-007)

**Finding (code reading).** Feature folders are committed. Every worktree of a Spec Kit repository whose branch descends from the main branch holds the main branch's `specs/` folders: in this repository every worktree holds `specs/001-…` to `specs/016-…`. The spec's assumption ("at least one feature folder under `specs/`") would therefore make every worktree a feature worktree, and the count on its row would be the repository's count, not the worktree's. The dashboard already solved the same problem for registered worktrees in 010 (`worktree_features`, research R3 there): a linked worktree lists its *own* features (branch name, Spec Kit current feature, reserved), plus features changed on its branch.

**Decision.** A candidate (R1) is a **feature worktree** when:
1. its `.specify` is a directory inside the worktree (the `marker_state` test `a` uses), and
2. it has at least one *own feature*: its branch name is a feature folder name (`observer.is_feature_dir_name`), or its `.specify/feature.json` names `specs/<id>` with a feature folder name.

The row's feature count is the number of distinct own features (in practice 1, sometimes 2 when the branch and `feature.json` disagree). "Changed on its branch" (010's third source) is not used for dimmed rows: it needs `git merge-base` and `git diff` per worktree, and the own-feature test already finds the playground's three worktrees.

Reads per candidate: one `lstat`/`scandir` of `.specify` (via `observer`'s boundary-checked `list_dir`) and one bounded read of `.specify/feature.json` (`read_current`, 64 KiB cap, resolved inside the worktree). Nothing else in the worktree is read.

**Spec correction (applied).** The Assumptions line that defined "holds a Spec Kit feature" now gives this definition, and FR-007's N counts own features. This keeps the user stories, the clarified row format and the acceptance cases unchanged.

**Alternatives.**
- Count `specs/` folders: misleading for the reason above.
- Include "changed on branch": two Git calls per unregistered worktree on every refresh, for rows the developer has not chosen to watch.

## R3. Registering from a dimmed row: guard, confirmation, log (FR-004–FR-006, FR-014, FR-015)

**Finding (code reading).** `a` today prompts for a path (`vim.ui.input`), validates it with `observer.check_project` and writes the record with `registry.add`. It is not logged in `actions.jsonl` and does not take the action guard, and it works without Herdr. `gate()` refuses every key when Herdr is absent, so it cannot be reused for registration.

**Decision.**
- `a` on a dimmed row and `D` on a project row or dimmed row open one confirmation (`confirm_select`) naming the path, or for `D` the count and each path: `Register 2 worktrees of specforge? ~/Munka/specforge.worktrees/002-a, ~/Munka/specforge.worktrees/003-b` with `Register` / `Cancel`.
- After confirming, a new `workspaces.register_worktrees(project, paths, cb)` runs under `herdr.begin_action('register')` (the 006 one-action token, which is local and works without Herdr), plus the dashboard's own `S.acting` and `inbox.sending()` checks. One `register` step per path: `check_project`, then `registry.add`, then `layout` update as `a` does. A failure of one path does not stop the others (spec edge case). The record goes to `actions.jsonl` with `action = "register"`, `authorized_by = "developer: confirmed dialog"`, one step per path, `result` `ok`, `partial` or `failed`. A declined confirmation is logged as `cancelled` through `workspaces.refuse` (FR-015).
- The registry record is the same one `a` writes (FR-006): `registry.add(canonical path)`. 016's registry watch then refreshes the other tabs.
- `a` on any other row, and `D` on rows other than project and dimmed rows, behave as today (`D` says "Put the cursor on a project or an unregistered worktree").

**Alternatives.** Register without the guard, like `a`: FR-014 asks for the guard, and running a registration during a `w` action could make the action's re-read see a half-changed registry. Log `a` too: out of scope; `a`'s behaviour stays unchanged.

## R4. `A` on a feature without a workspace (FR-008, FR-013, FR-016a)

**Finding (schema, code reading).** `worktree.create` and `worktree.open` both return `root_pane` (`PaneInfo`) and `tab` in Herdr 0.9.5. The 005 contract only listed `root_pane` for `worktree.create`; the schema shows `worktree_opened` carries `root_pane`, `tab`, `workspace`, `worktree` and `already_open`. The fake server in `tests/support.lua` already returns a pane for `worktree.open`. `M.open()` builds exactly the steps that create what is missing (branch, worktree, workspace, register, label, focus). `M.start()` runs `step_agent` on `ctx.root_pane` after `worktree.create`.

**Decision.** `A` on a feature without a workspace runs `M.open()` with a new option `agent = cfg`. The open steps are unchanged, except that the `workspace` step (`worktree.open`) and `worktree` step (`worktree.create`) record `ctx.root_pane`, and `step_agent(name, cfg)` runs after the label step and before focus, as in `start`. So the developer gets one workspace whose first pane runs the agent, and no extra tab (FR-008). No start line is typed (FR-012): `step_start_line` is not added.

- The confirmation is `open_feature`'s dialog with a different title and one more line: `Open 017-x and start agent claude?` … `  Agent     claude in the first pane (nothing typed)`. Its items are `Open and start agent` (or `Keep tag` / `Replace tag` as today), `Change base…` when the branch is new, and `Cancel`. One confirmation covers both steps.
- Feature in the main checkout without a workspace: refused as `w` refuses it today; nothing opens.
- No agent configured, or Herdr absent: today's refusals run before any dialog (FR-013).
- Agent start fails after the workspace opened: `run_co` stops at the failed step and reports `partial`. The workspace stays (FR-016a). `describe()` gains a hint for this case: `…; FAILED agent: <reason>. Press A again to start the agent (in the first pane if it is idle, otherwise in a new tab)`.
- `worktree.open` returns `already_open = true` with the existing workspace when Herdr already had one (a race with another tab). Then `root_pane` is that workspace's root pane, which may not be empty: in that case the step does not start the agent there, but falls through to R5's decision on a fresh snapshot.
- The action log names the action `start_agent`, so `actions.jsonl` shows one record with the steps `workspace`, `register`, `label`, `agent`, `focus`.

**Alternatives.** Run `open`, then `start_agent` as two actions: two log records and two confirmations, and `start_agent` would add a tab (the P5 problem). Use `workspace.create`: SpecForge only opens workspaces through `worktree.*`, so the workspace is linked to the worktree (005).

## R5. Deciding "idle, empty shell" (FR-009–FR-011)

**Finding (schema, CLI help).** Herdr 0.9.5 offers, read-only:
- In the snapshot: `tabs[]` (`tab_id`, `workspace_id`, `number`, `pane_count`), `panes[]` (`pane_id`, `tab_id`, `agent`, `display_agent`, `agent_status`, `revision`), and workspaces with `tab_count` and `pane_count`.
- `pane.process_info {pane_id}` → `shell_pid`, `foreground_process_group_id`, `foreground_processes[] {pid, name, argv}`.
- `pane.read {pane_id, source = "visible", strip_ansi}` → the visible text. Already in SpecForge's read allow-list (006).

`agent.start` requires "an existing pane at an interactive shell prompt" (`herdr agent start --help`) and answers `agent_pane_busy` otherwise. Herdr does not document whether text typed at the prompt but not submitted counts as "at the prompt". No field reports the shell's pending input.

**Decision.** `A` on a feature with a workspace reuses the **first pane** only when every check below passes. Any failed, missing or unknown answer means a new tab (FR-011).
1. The first pane is the only pane of the workspace's lowest-numbered tab (`tabs[].number`, `pane_count == 1`).
2. It has no agent: `agent` and `display_agent` are null in a fresh snapshot.
3. No command runs in it: `pane.process_info` gives a `shell_pid`, and `foreground_process_group_id` equals `shell_pid` (an interactive shell leads its own process group, so any running command would own the foreground group instead).
4. Nothing is typed at its prompt: the last non-empty line of `pane.read` (`visible`, ANSI stripped, trailing spaces trimmed) ends with a prompt character, by default one of `$ % # > ❯ ➜ λ`. Text typed after a prompt makes the line end with that text, so the check fails and a tab is added. A right-side prompt (zsh `RPROMPT`) or an unusual prompt also fails, which is safe. The list can be changed with `vim.g.specforge.prompt_chars`.

All four run inside the action, right before `agent.start`, after the confirmation. The steps are recorded as one `first_pane` step: `ok` with `skipped = "first pane not empty: <reason>"` when a tab is used, or `ok` when the pane is reused, so the log shows why (FR-015).

**Best-effort (constitution VI).** The detection is a heuristic and is reviewed only against this stated scope:
- It may miss an idle shell (unusual prompt, right prompt, split first tab) and add a tab. That is a limitation, not a blocker.
- Known gap: typed text that itself ends with a prompt character (for example `echo $`) passes check 4. This is contrived input; it is a limitation.
- The developer could type into the pane between the check and `agent.start` (well under a second). The developer is in the dashboard pressing `A` at that moment; this is a limitation.

**To verify at implementation (Q-live-017, quickstart).** On an isolated headless Herdr server: (a) a new workspace's root pane passes all four checks once the shell is ready; (b) after `pane.send_text` of unsubmitted text (as Q-live-008 does), check 4 fails; (c) with `sleep 30` running, check 3 fails; (d) what `agent.start` does with unsubmitted text at the prompt, recorded here. If (a) fails on a standard `zsh`/`bash` prompt, the prompt list is corrected; if it cannot pass, Story 3 ships disabled (always a new tab), which FR-011 still allows, and the maintainer is told.

**Verified at implementation (Q-live-017, Herdr 0.9.5, 2026-12-20).** On the isolated headless server, with a plain-git worktree opened by `worktree.open` (it returned `root_pane.pane_id` and `already_open`) and the default `zsh` prompt of an empty `HOME` (`user@host 017-live %`):
- (a) Once the prompt showed, all four checks passed: `reuse = true` on the root pane. Story 3 ships enabled.
- (b) After `pane.send_input` of `echo hi` with no keys, check 4 failed (`text is typed at the prompt or the prompt is not recognised`).
- (c) With `sleep 30` running, check 3 failed (`a command is running`): `foreground_process_group_id` differed from `shell_pid`.
- (d) With `echo hi` typed but not submitted, `agent.start` (kind `kiro`, not installed) answered **ok**. It appended its own command to the typed text and ran the result: the screen showed `% echo hikiro-cli`, then `hikiro-cli`. So Herdr does not refuse a prompt with typed text; it runs it. Check 4 is what protects the developer's text, and its known gaps (above) are the only way that text could be lost.
- `pane.process_info` answers `{ type = "pane_process_info", process_info = { pane_id, shell_pid, foreground_process_group_id, foreground_processes, tty } }`. The result key is `process_info`, as in the schema; the fake server uses the same shape.

**Alternatives.**
- Trust `agent.start`'s own `agent_pane_busy` check: it only says whether the shell is at a prompt, not whether text is typed there; it could lose typed text.
- Reuse only a pane SpecForge itself just opened: SpecForge cannot know what happened in it since, so the typed-text check is still needed.
- Compare the pane's `revision` with one recorded at `w`: the prompt drawing itself changes the revision after `w`, so this rejects nearly every pane.
- Clear the prompt line (send `C-u`) before starting: sends input the developer did not approve, and loses typed text, which the input forbids.

## R6. The main checkout's "No features" line (FR-007)

**Finding (code reading).** `dashboard.lua` line 812 adds `No features: no feature folders under specs/.` when a checkout's observation has no features and no error. For a main checkout this is drawn before its worktree rows.

**Decision.** When the checkout is the group's main checkout and N > 0, where N is the number of distinct own features (R2) over the group's registered linked worktrees and its dimmed rows, the line reads `No features here; N in worktrees below.` (`1 in worktrees below` reads naturally, so no plural form is needed). Otherwise it is unchanged. Registered worktrees use the same own-feature test (branch or `feature.json`) for the count, so the number does not depend on whether a worktree is registered.

**Alternatives.** Count every feature listed under registered worktrees (including "changed on branch"): the count would change meaning between registered and dimmed rows.

## R7. Keys and rows that do not act on dimmed rows (FR-001a, FR-004)

**Finding (code reading).** Feature actions start from `feature_row()`, which looks for a `kind = 'feature'` row; project actions look at `kind = 'project' | 'worktree'`. `D` is not mapped.

**Decision.** Dimmed rows get `kind = 'unregistered'` with `{ path, main, own }`. `feature_row()` already returns nil for them; `w`, `A`, `X` on a dimmed row say `<name> is not registered: press a to register it, or D for all of this project's worktrees` instead of their generic "put the cursor on a feature" message. `<CR>` on a dimmed row does nothing but show the same message. `x` (remove) does nothing on it, since it has no record. `D` is mapped as `Register all unregistered worktrees of the project`. The dimmed style is `SpecForgeUnregistered`, linked by default to the existing dim group (`ui.DIM`); slice D may restyle it.

**Alternatives.** A separate section for unregistered worktrees: they belong to their project, and the spec places them under it.

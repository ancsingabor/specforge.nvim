# Tasks: Feature Workspaces

Implement against these documents:
- [spec.md](spec.md) and [plan.md](plan.md)
- [research.md](research.md) and the [data model](data-model.md)
- the [Herdr contract](contracts/herdr.md) and the [dashboard changes](contracts/dashboard.md)
- the [validation guide](quickstart.md).

Paths are relative to the repository root. Run with Neovim 0.12.2 on macOS.

**Rules for tests:**
- **Isolation:** never connect to the maintainer's Herdr session, and never touch a real repository other than temporary scratch repositories. Use the fake server, or the isolated server of `tests/herdr_live.sh`.
- **Suites:** after every task, `tests/observer.lua`, `tests/reader.lua`, `tests/agents.lua` and (once T002 exists) `tests/workspaces.lua` must pass. Run each with `nvim --headless --clean -l <file>`.
- **Lean testing:** the cases are W1–W10 from the quickstart, and nothing more.

**Parallel work:** a [P] task may run alongside other [P] tasks of the same phase once its prerequisites are complete.

## Phase 1 — Setup

- [X] T001 Move the shared test code out of `tests/agents.lua` into `tests/support.lua`, a module loaded with `dofile` that returns a table. `tests/agents.lua` must pass unchanged in behaviour.
  - **Runner:** `fail`, `check`, `eq`, `wait_until`, `test` and the exit-code logic.
  - **Fake server:** `fake_herdr`.
  - **Fixtures and dashboard helpers:** `write`, `git`, `make_checkout`, `make_worktree`, `register`, `pane`, `snapshot`, `inventory`, `open_dashboard`, `expand_all`, `goto_row`, `press`, `lines`, `text` and `has`.
  - **Isolation:** setting the isolated `XDG_STATE_HOME`, `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` stays at the top of each test file, before any `require('specforge.…')`.
- [X] T002 Create `tests/workspaces.lua`, which loads `tests/support.lua`. It has an empty case list and is added to `tests/offline.sh` after the agents suite.
  - **Fixture:** `make_repo()`, a scratch repository built with `make_checkout`:
    - spec folders `001-a`, `002-b`, `003-reports` and `004-d` on `main`
    - branches `003-reports` (with no worktree) and `006-later` (with no spec)
    - `vim.g.specforge.worktree_dir = TMP .. '/wt'`.
  - **Fake server:** extend `fake_herdr` in `tests/support.lua` with handlers for the eight action methods in the [contract](contracts/herdr.md):
    - **Worktrees:** `worktree.create`, `worktree.open` and `worktree.remove` run real `git worktree add/remove` in `params.cwd`'s repository (`remove` refuses a dirty worktree with `dirty_worktree_requires_force` and the main checkout with `not_linked_worktree`). They add or remove a workspace in the scripted snapshot, with `worktree.checkout_path` set, and return the result shapes from the contract.
    - **Workspaces:** `workspace.report_metadata` sets `tokens`. `workspace.focus` and `workspace.close` update the snapshot.
    - **Tabs and agents:** `tab.create` adds a pane. `agent.start` adds an agent unless `kind` is in `opts.unsupported_kinds`.
    - **Injected failures:** `fail_once(method, code)` makes the next call of `method` fail with `code`.

## Phase 2 — Foundations (block every user story)

- [X] T003 Split the allow-list in `lua/specforge/herdr.lua`:
  - **Read and action lists:** keep `ALLOWED` for the four read methods. Add `ACTIONS` with `worktree.create`, `worktree.open`, `worktree.remove`, `workspace.report_metadata`, `workspace.focus`, `workspace.close`, `tab.create` and `agent.start`.
  - **Action tokens:** add `begin_action(name)`, which returns a fresh token, and `end_action(token)`.
  - **`act(method, params, token, cb)`:** it `error()`s unless `method` is in `ACTIONS` and `token` is the live token. It uses the same transport and timeouts as `request`, and validates `result.type` against the contract table (`worktree_created`, `worktree_opened`, `worktree_removed`, `agent_started`, `ok`).
  - **Errors:** the callback receives `{code, message}`, with `message` sanitized and cut to one line.
  - **Read path:** `request` still refuses action methods.
- [X] T004 Create `lua/specforge/workspaces.lua`, the reading and naming part (no writes):
  - **`clean_name(s)`:** lowercase; replace runs of characters outside `[a-z0-9]` with `-`; trim `-`; cut to 40 characters, then trim `-` again. Return nil when the result is empty.
  - **`valid_short(s)`:** `^[a-z0-9]+(-[a-z0-9]+)*$` and 1–40 characters.
  - **`read_repo(checkout, cb)`:** read-only `git -C` calls, with `core.fsmonitor=false` as in `agents.lua`:
    - `common_dir`: `rev-parse --path-format=absolute --git-common-dir`
    - `main_checkout` and `worktrees[]` (`{path, branch}`): the first and all entries of `worktree list --porcelain`
    - `branches`: `for-each-ref --format=%(refname:short) refs/heads`
    - `base_default` (R7): `symbolic-ref -q refs/remotes/origin/HEAD` with `origin/` removed, else `main`, else `master` if it exists, else the main checkout's current branch
    - `numbering`: `.specify/init-options.json` `feature_numbering`, else `branch_numbering`, else `sequential`.

    A path that is not a Git repository gives `{error='Not a Git repository'}`.
  - **`next_name(repo, short, checkouts, now)`:**
    - Sequential: 1 + the highest leading number of `^(%d%d%d+)-` found in the `specs/` folder names of the registered checkouts whose common dir equals `repo.common_dir`, in `repo.branches` and in the `repo.worktrees` branches. Padded to 3 digits.
    - Timestamp: `os.date('%Y%m%d-%H%M%S', now)`.
    - Returns `name`, and it must pass `observer.is_feature_dir_name`.
  - **`name_in_use(repo, name, checkouts)`:** true when a branch, a worktree branch or a `specs/<name>` folder in a registered checkout of that repository already uses it.
  - **`default_folder(repo, name)`** (R6): `vim.g.specforge.worktree_dir .. '/<repo name>/<name>'` if set, else `<dirname(main_checkout)>/<basename(main_checkout)>.worktrees/<name>`.
  - **`folder_ok(path, checkouts)`:** refuse when the path exists, lies inside any registered checkout, or its nearest existing parent is not writable.
  - **`agent_config(main_checkout)`:** `project_agents[main_checkout]`, else `agent`, else nil.
    - **Validation:** "`kind` is a non-empty string matching `^[A-Za-z0-9_.-]{1,64}$`", and "`args` is a list of strings, at most 32 of them, each at most 256 characters".
    - An invalid config returns `nil, reason`, and the dashboard reports it once.
- [X] T005 In `lua/specforge/workspaces.lua`, add `status(repo, name, snapshot, checkouts)` per the [data model](data-model.md#feature-workspace):
  - **Parts:** `branch`, `worktree` (its path), `workspace` (the snapshot workspace whose `worktree.checkout_path` equals the worktree path after `vim.uv.fs_realpath` on both, so `/private/tmp` matches `/tmp`), `label` (`tokens.specforge_feature == name`) and `registered`.
  - **Summary:** `complete`, `none` or `partial`, with `missing` in the order branch, worktree, workspace, label, registered.
  - **`mismatch`:** the worktree's `.specify/feature.json` names a folder other than `specs/<name>`. Read it with `observer._resolve_within`, as `agents.lua` does.
  - **`label_mismatch`:** the feature's workspace has a `specforge_feature` token that is not `name`, for example a label set by hand that disagrees with the worktree's branch (spec edge case). Feature 004's placement is unchanged: the label still wins.
- [X] T006 In `lua/specforge/workspaces.lua`, add the action log (R10). `log(record)` appends one JSON line to `stdpath('state')/specforge/actions.jsonl`, with these fields: `time` (UTC ISO 8601), `session` (`{herdr_socket = herdr.socket_path(), nvim_pid = vim.fn.getpid()}`), `action` (`start|open|start_agent|close`), `authorized_by` (`developer: confirmed dialog` for start, open and start agent; `developer: typed name` for close; `developer: focus only` for an open that only focuses; `none` for cancelled and refused records), `project` (main checkout), `feature`, `steps` (`[{step, ok, error?}]`, errors sanitized) and `result` (`ok|partial|refused|failed|cancelled`). It never writes agent output.
- [X] T007 [P] In `tests/workspaces.lua`, add W8: `clean_name('Export CSV!') == 'export-csv'`. `../x` cleans to `x`. A 300-character input is cut to 40. Control characters are removed. A branch name containing ESC is sanitized when shown. `herdr.act` is never called for a rejected name.

## Phase 3 — User Story 1: Start a new feature (P1) 🎯 MVP

**Goal:** `n`, then a short name and one confirmation, gives one branch, one worktree, one workspace and one label for the same feature.
**Independent test:** W1, W2, W3 and W4.

- [X] T008 [US1] In `lua/specforge/workspaces.lua`, add `run(action, plan, cb)`, the step runner shared by all actions:
  - It calls `herdr.begin_action`, runs the listed steps in order, and stops at the first failure.
  - A timeout or connection loss is not retried. Instead the runner re-reads Git and a fresh snapshot (`herdr.resync` and `read_repo`) and reports the parts that exist (constitution III).
  - It ends the action token, logs the record (T006) and calls `cb({result, steps, status})`.
- [X] T009 [US1] In `lua/specforge/workspaces.lua`, add `start(project_checkout, short, opts, cb)`. The steps:
  1. **Recheck:** if `name_in_use` or `folder_ok` fails, return `refused` (R5).
  2. **Create:** `worktree.create {cwd=main_checkout, branch=name, base=opts.base, path=folder, label=name, focus=false}`.
  3. **Register:** `registry.add(folder)`.
  4. **Label:** `workspace.report_metadata {workspace_id, source='specforge', tokens={specforge_feature=name}}`.
  5. **Spec Kit setting:** write `.specify/feature.json` = `{"feature_directory":"specs/<name>"}` in the worktree, only when `git -C <folder> check-ignore -q .specify/feature.json` succeeds. Otherwise record the step as skipped, with the reason "feature.json is not ignored by Git here" (R4).
  6. **Agent:** if `opts.agent`, `agent.start {name='<kind>-<number>', kind, args, pane_id=root_pane.pane_id, timeout_ms=10000}`. A failure here leaves the earlier parts in place (US2 scenario 4).
  7. **Focus:** `workspace.focus {workspace_id}`.
- [X] T010 [US1] In `lua/specforge/observer.lua`, add the reserved feature (FR-004, data model):
  - **When:** a checkout's current branch passes `is_feature_dir_name` and `specs/<branch>` does not exist. Read the branch with the same read-only Git call `agents.lua` uses.
  - **Row:** add one feature with ID = the branch, phase `not specified yet`, and no artifacts.
  - **Replacement:** when the folder exists, the normal Feature 001 feature replaces it.
  - **Other features:** no change to the phase rules of other features.
- [X] T011 [US1] In `lua/specforge/agents.lua`, include the checkout's reserved feature ID in the `features` list passed to `M.place`, so a label `005-export-csv` places the agent (source `label`) and does not report "label names no feature".
- [X] T012 [US1] In `lua/specforge/dashboard.lua`, add the `n` key and the confirmation per the [dashboard contract](contracts/dashboard.md):
  - **When available:** on a project or feature row, only when the Herdr status is `live` and the checkout is a Git repository. Otherwise show `Feature workspaces need Herdr: <Herdr line>` or `Not a Git repository`.
  - **Name prompt:** `vim.ui.input` with prompt `Short name: `, then `clean_name`. If the result differs from the input, show it in the prompt for confirmation.
  - **Confirmation:** `vim.ui.select` with the lines from the contract. `Change base…` asks with `vim.ui.input` for a local branch name in `repo.branches`, then shows the dialog again. Escape or `Cancel` logs a `cancelled` record and creates nothing.
  - **On success:** set the unnamed register to `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> ` and show the success message from the contract.
  - **On a partial result:** show the step summary.
  - **Afterwards:** refresh the registry, observations, Git and the snapshot, and put the cursor on the new feature in the new worktree's project entry.
- [X] T013 [US1] In `lua/specforge/dashboard.lua`, add the `Workspace` row under an expanded feature, before the agent rows:
  - **States:** `complete`, `missing: … (press w)`, `none (press w to open one)`, the mismatch warning and the label warning `⚠ label "<token>" does not match branch <name>`.
  - **When Herdr is not live:** `Workspace: not observed (<Herdr line>)`.
  - **Git reads:** once per repository per refresh, cached for the render.
  - **Hint line:** update it to the contract's text.
- [X] T014 [US1] In `tests/workspaces.lua`, add W1, W2, W3 and W4 as written in the [quickstart](quickstart.md). W3 also sets the workspace token to `999-other` and checks for the label warning. Its `w` part (`Keep label`, then `Replace label`) needs T016 and is enabled in T017. Run W4 as a loop over three injected failures, with the same checks each time: `fail_once('worktree.create', 'worktree_create_failed')`, `fail_once('workspace.report_metadata', 'internal')` and `fail_once('workspace.focus', 'internal')`. After the `worktree.create` failure, check that nothing exists and that `n` again gives the same number. After the other two failures, check that pressing `w` twice sends only the missing calls (W4 needs T016; until then, mark it pending).

## Phase 4 — User Story 3: Open an existing feature in a workspace (P2)

**Goal:** `w` creates only what is missing, or only focuses.
**Independent test:** W4 and W5.

- [X] T015 [US3] In `lua/specforge/workspaces.lua`, add `open(checkout, name, opts, cb)`. The steps:
  1. **No branch:** if the branch is missing, `worktree.create` with `base=opts.base`, which creates the branch.
  2. **Branch with no worktree:** `worktree.create` with the existing branch (no `base`) and the default folder, then `registry.add`.
  3. **Worktree with no workspace:** `worktree.open {cwd=main_checkout, path, label=name}`.
  4. **Worktree not registered:** `registry.add`, only when `folder_ok` passes the inside-another-checkout rule. Otherwise report "worktree is inside another checkout; not registered".
  5. **Label:** if the workspace has no `specforge_feature` token, `report_metadata`. If it has a different one (`label_mismatch`), call `report_metadata` only when the developer chose `Replace label` in the confirmation (T016). Otherwise skip the step, record it as `kept hand-set label`, and keep the warning (spec edge case: the hand-set label wins; FR-010).
  6. **Always:** `workspace.focus`.

  When `status` is `complete`, only step 6 runs.
- [X] T016 [US3] In `lua/specforge/dashboard.lua`, add the `w` key on a feature row.
  - **Complete:** focus immediately.
  - **Otherwise:** a `vim.ui.select` confirmation lists the missing steps. When the branch is missing, it also shows `Branch <name> (new, from <base>)` and `Change base…`.
  - **Hand-set label:** when `label_mismatch` is set, the dialog shows `Label "<token>" set by hand (does not match <name>)` and offers `Keep label` (the default, first in the list) and `Replace label`. When `Keep label` is chosen and nothing else is missing, the action only focuses.
  - Unavailable without Herdr, as for `n`.
- [X] T017 [US3] In `tests/workspaces.lua`, add W5 and enable the `w` parts of W3 and W4.

## Phase 5 — User Story 2: Start an agent with the feature (P2)

**Goal:** a configured Herdr agent kind starts in the feature's workspace, and nothing is sent to it afterwards.
**Independent test:** W6.

- [X] T018 [US2] In `lua/specforge/workspaces.lua`, add `start_agent(checkout, name, cb)`:
  - It needs `status.workspace`.
  - Steps: `tab.create {workspace_id, cwd=<worktree>, focus=true}`, then `agent.start` in the new tab's pane with the configured `kind` and `args`.
  - `unsupported_agent_kind` gives the message `Herdr has no agent kind '<kind>'`.
- [X] T019 [US2] In `lua/specforge/dashboard.lua`:
  - Offer `Start with agent` in `n`'s confirmation, and the `A` key on a feature with a workspace, only when `agent_config` returns a config.
  - Without one, `A` says `No agent configured: set vim.g.specforge.agent = { kind = '<Herdr agent kind>' }`.
  - Show an agent with `launch_pending` as `starting` (R3 limitation).
- [X] T020 [US2] In `tests/workspaces.lua`, add W6.

## Phase 6 — User Story 4: Close a finished feature's workspace (P3)

**Goal:** remove a clean, idle feature's worktree and workspace, keeping the branch.
**Independent test:** W7.

- [X] T021 [US4] In `lua/specforge/workspaces.lua`, add `close(checkout, name, confirm, cb)` with the R8 checks, in this order:
  1. **Main checkout:** if the feature's checkout is the main checkout, offer only `workspace.close` of a workspace whose `specforge_feature` token equals `name`, and never remove anything.
  2. **Agent busy:** a fresh snapshot (`herdr.resync`) shows an agent in the workspace with state `working` or `blocked`: refuse, naming it.
  3. **Changes:** `git -C <worktree> status --porcelain=v1 -uall` is not empty: refuse, listing the first 10 paths and the total count.
  4. **Confirmation:** `confirm(name)` must return exactly `name`.
  5. **Remove:** `worktree.remove {workspace_id}` with no `force` key, then `registry.remove(worktree)`.

  `not_linked_worktree` gives the message "Open this feature in a workspace once (w), then close it". Every refusal is logged as `refused`.
- [X] T022 [US4] In `lua/specforge/dashboard.lua`, add the `X` key. `confirm` uses `vim.ui.input` with the prompt `Type <name> to remove its worktree (branch is kept): `. Afterwards, refresh and move the cursor to the nearest row.
- [X] T023 [US4] In `tests/workspaces.lua`, add W7.

## Phase 7 — Polish and cross-cutting

- [X] T024 In `tests/workspaces.lua`, add W9 (Herdr absent and incompatible: the four keys refuse, and nothing is created) and W10:
  - Over all earlier cases, action methods appear in the fake server's log only between `begin_action` and `end_action`.
  - `herdr.act` without a token raises.
  - The main checkout's `git status --porcelain` and `HEAD` are unchanged.
  - Git saw no `fetch`, `push` or `branch -d/-D` (the fixture has no remote, and `git` is wrapped in the test to record its arguments).
  - `actions.jsonl` has one line per action, each with `session` and `authorized_by` set as in T006, and no agent text.
- [X] T025 [P] Extend `tests/herdr_live.lua` with Q-live-005, steps 1–5 of the [quickstart](quickstart.md#q-live-005-testsherdr_livesh-boundary-test), against the isolated server. The scratch repository lives under `LIVE_TMP`.
- [X] T026 [P] Update `VISION.md`'s delivery sequence (spec clarification 1):
  - **004b:** rename it to 005 Feature Workspaces, marked "(in progress)".
  - **Later slices:** Human Inbox & Decision Engine becomes 006, and Evidence Hooks & Completion Gate becomes 007.
  - **Open design questions:** the sentence "Workspace isolation remains open, for 004b" becomes "Workspace isolation is settled by 005 (Herdr-managed worktrees in sibling folders)".
- [X] T027 [P] Update `specs/004-herdr-agent-observer/contracts/herdr.md`'s "Not used in this slice" note to point to `specs/005-feature-workspaces/contracts/herdr.md` for the methods 005 adds. Change nothing else in 004.
- [X] T028 Run `tests/offline.sh` and `tests/herdr_live.sh`, then write `specs/005-feature-workspaces/verification.md` in the 004 format:
  - the tested commit
  - the mapping from each FR and SC to W1–W10, Q-live-005 or dogfooding
  - the expected limitations from the quickstart
  - Review 1 and Review 2 sections, left empty for the verifier.
- [X] T029 Dogfooding (SC-006, done by the maintainer): follow the quickstart's dogfooding steps 1–4 in SpecForge itself, and record the findings in `verification.md`.

## Dependencies

- **Setup:** T001 → T002.
- **Foundations:**
  - T003, then T004 → T005 → T006, in order.
  - T007 [P] needs only T004.
- **US1 (MVP):** T008 → T009, then T010 → T011, then T012 → T013 → T014. It needs all of Phase 2.
- **US3:** T015 → T016 → T017. It needs T008 and T013. The `w` part of W4 is finished here.
- **US2:** T018 → T019 → T020. It needs T009 (the agent option at start) and T016 (the feature workspace exists).
- **US4:** T021 → T022 → T023. It needs T008 and T013. It is independent of US2 and US3, apart from its message pointing to `w`.
- **Polish:**
  - T024 needs every story.
  - T025, T026 and T027 can run any time after Phase 2.
  - T028 comes after all the others, then T029.

## Parallel examples

- After T004: T007 alongside T005 and T006.
- After Phase 2: T025, T026 and T027 alongside the US1 work.
- After US1: US4 (T021–T023) and US3 (T015–T017) touch the same two files, so run them one after the other, not in parallel.

## Implementation strategy

1. **MVP:** Phases 1–3. `n` starts a feature, the dashboard shows it, and a rerun is safe. This alone is worth dogfooding.
2. **Then:** US3, so `w` makes interrupted starts and older features usable. Then US2 (agents), then US4 (close).
3. **Finally:** Phase 7, one clean-checkout run, then at most two reviews (constitution VI).

# Verification: Feature Workspaces

## Implementer record (T028)

**Tested state:** the implementation of T001–T027 as committed in `dda9b53` (2026-12-01) on branch `005-feature-workspaces`. The runs below were made on that working tree just before the commit.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, Herdr 0.9.5 (protocol 22), Spec Kit 1.4.0.

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/observer.lua` | 29 passed, 0 failed |
| `nvim --headless --clean -l tests/reader.lua` | 46 passed, 0 failed |
| `nvim --headless --clean -l tests/agents.lua` | 18 passed, 0 failed (unchanged count after the T001 move to `tests/support.lua`) |
| `nvim --headless --clean -l tests/workspaces.lua` | 12 passed, 0 failed, in each of 10 consecutive runs (SC-001) |
| `tests/offline.sh` | probe blocked; 29 + 46 + 18 + 12 passed |
| `tests/herdr_live.sh` | `herdr_live: Q-live-005 ok`, `herdr_live: ok (0.9.5)`, about 1 s, isolated `HOME` |

**Isolation checks:**
- Every headless suite sets its own `HERDR_SOCKET_PATH`, `XDG_STATE_HOME` and an empty `HERDR_PANE_ID` before loading SpecForge. `tests/support.lua` refuses to load unless the socket is under `/tmp`.
- `tests/workspaces.lua` works only in scratch repositories under its temporary folder. No `sfw-` folder was left in `/tmp` after the 10 runs.
- During `tests/herdr_live.sh`, the maintainer's own Herdr session was not contacted. The Q-live-005 repository lives under `LIVE_TMP` and is removed with it.

**Requirement map:**

| ID | Check |
| --- | --- |
| FR-001 | W1 (confirmation shows number, branch, folder and base), W2 (cancel creates nothing) |
| FR-002 | W1 (007 because branch `006-later` counts), W4 (same number offered again after a failed create), `name_in_use` recheck in `start` |
| FR-003 | W1 (one branch, worktree, workspace, label; `feature.json`; focus), W3 (`feature.json` mismatch flagged) |
| FR-004 | W1 (`not specified yet`), W3 (one row with the artifact phase after `spec.md` appears) |
| FR-005 | W1, W3, W4 (`missing: label (press w)`) |
| FR-006 | W5 (existing branch: no new branch; no branch: from the base; complete: focus only), W3 (Keep and Replace label) |
| FR-007 | W6 (agent in the root pane at start; `A` gives a new tab and agent; unsupported kind; nothing offered without configuration) |
| FR-008 | W7 (untracked file, blocked agent, wrong name, clean removal keeps the branch, main checkout gets only `workspace.close`) |
| FR-009 | W4 (three injected failures; rerun with `n` or `w` leaves one branch, worktree and workspace) |
| FR-010 | W10 (no fetch, push, merge, commit, checkout, branch deletion or worktree change by SpecForge's own git), `main_guard` in every case (main checkout status, HEAD and branch unchanged), W3 (hand-set label kept unless replaced) |
| FR-011 | W1 (folder under `worktree_dir`, registered), W8 (names cleaned or rejected before any request) |
| FR-012 | W10 (action methods only between `begin_action` and `end_action`; `act` without or with a stale token raises; `request` refuses action methods), Q-live-005 |
| FR-013 | W9 (absent and incompatible Herdr: `n`, `w`, `A`, `X` refuse; nothing created or logged); observer, reader and agents suites unchanged |
| FR-014 | W2, W5, W10 (one record per action, `session`, `authorized_by`, UTC time, no agent text) |
| SC-001 | W1, 10 runs |
| SC-002 | W1, W3 |
| SC-003 | W4 |
| SC-004 | W10 and `main_guard` |
| SC-005 | W7 |
| SC-006 | Dogfooding (T029, maintainer) |

**Deviations from the task text, for the reviewers:**
- **Reserved feature (T010, T011).** Feature 001's suite forbids any subprocess in `observer.lua` and during dashboard work while Herdr is absent (001 FR-008, SC-004). So `observer.with_reserved(result, branch)` is a pure function, and the dashboard passes the branch from its Git read (`workspaces.read_repo`). Because the observation's feature list then contains the reserved feature, Feature 004's placement finds it with no change in `agents.lua`. A reserved row appears only when no spec folder has the same number, because Spec Kit and 004 match a branch to its feature by number (`005-x` belongs to `005-c`).
- **Git is read only while Herdr is live.** Without Herdr, the dashboard runs no process, as before. A started feature that has no spec folder yet is therefore listed only while Herdr is live.
- **Action reply timeouts.** `herdr.act` uses the same transport, but a reply timeout of 10 s (13 s for `agent.start`, which is sent with `timeout_ms = 10000`) instead of 3 s, because the `worktree.*` methods run Git.
- **`fresh_snapshot`.** `herdr.lua` gained `fresh_snapshot(cb)`: one validated `session.snapshot` read that actions start from (R9, R8 step 2).
- **Main checkout.** When a feature's branch is checked out in the main checkout, SpecForge never labels its workspace (Herdr's repository parent, FR-010). The row shows `main checkout`, and `w` only focuses an existing workspace.
- **`start_agent` with an unsupported kind** reports `partial`, not `failed`, because the new tab was created before `agent.start` failed. The workspace is kept, and the failure is named.
- **Agent `starting`.** An agent that Herdr reports with `launch_pending` shows as `starting` (R3). `starting` is a new value in `agents.STATES`.
- **`tests/support.lua`** derives `TMP` from `HERDR_SOCKET_PATH`, so each test file still sets the isolated variables at its top. The fake server is stopped by the runner for every fake created in the test.

**Expected limitations (stated before review, quickstart):**
- A missing agent program is not an error in Herdr 0.9.5. The agent shows as `starting` while Herdr reports `launch_pending` (R3).
- If no workspace is open for the main checkout, Herdr opens one as the repository parent (R1).
- A branch created by another tool between the collision check and `worktree.create` would be checked out instead of created (R5).
- A worktree never opened through Herdr can be closed only after `w` has opened it once (R8).
- Without Herdr, a reserved feature (branch with no spec folder yet) is not listed (deviation above).

## Dogfooding (T029)

**Run:** 2026-12-01, by the maintainer (with Claude reading along), in SpecForge itself, on `dda9b53`, in the maintainer's own Herdr 0.9.5 session. Neovim with LazyVim (its own `vim.ui.select` and `vim.ui.input`), zsh with a user configuration, `vim.g.specforge = { agent = { kind = 'claude' } }` set in the lazy.nvim spec's `init`.

| Step | What was done | Result |
| --- | --- | --- |
| 1 | `n` on SpecForge, name `trial`, "Start with agent" | `partial`: branch `006-trial` from `main`, worktree, registration, label and `feature.json` done; agent failed (finding 3). The workspace was nested under the `specforge` workspace. `A` then started `claude` in a new tab. |
| 2 | `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/006-trial …` in the agent | Spec written on branch `006-trial`, no extra branch. Agent shown as `working`, then `idle`, with `[label]`; `f` focused it. After `r`, one `006-trial` row with `Spec present`; the reserved row was gone. |
| 3 | `w` on `004-herdr-agent-observer` (branch, no worktree) | `ok`: worktree for the existing branch, no new branch, workspace labelled and focused. |
| 4 | `X` on `006-trial`, then on `004-herdr-agent-observer` | First refused with the two untracked spec files named. After they were deleted, closed with the typed name: workspace closed, worktree removed, registry entry removed, branch kept. `004` closed the same way (after one mistyped name, which was refused). Main checkout unchanged throughout. |

**Findings (to fix before review):**
1. **Agent hint.** The dashboard's "No agent configured" message suggests `vim.g.specforge.agent = { … }`. That line has no effect, since `vim.g` returns a copy of the table, or it errors if `vim.g.specforge` is unset. It should suggest `vim.g.specforge = { agent = { kind = '…' } }`.
2. **`n` confirmation unreadable.** In LazyVim's picker the multi-line confirmation is squeezed into a one-line title and cut from the left. The number, branch and base are hidden (FR-001). The tests script `vim.ui.select`, so they never saw a real picker.
3. **Agent started too early at `n`.** `agent.start` is sent right after `worktree.create`, before the new pane's shell is at its prompt. Herdr refuses it with `agent_pane_busy: agent target pane w4:p1 is not an available shell`. The fake server and the live test, with its empty `HOME` and fast shell, never wait. `A` works because the shell is ready by then.
4. **No next step after a partial start.** The `/speckit-specify …` line is copied only when every step succeeded, even when only the agent failed and the workspace is ready.
5. **`x` next to `X`.** Lowercase `x` (001: remove project from the registry) was pressed instead of `X`. It acted at once, without asking. Nothing was lost, and `a` restored the project, but the two keys are one Shift apart.
6. **Message wording for `w`.** On an existing branch the message reads "done branch, worktree, …", although no branch was created.
7. **`X` prompt cut off.** For a long name, `Type 004-herdr-agent-observer to remove its worktree (branch is kept)` is cut from the left in LazyVim's input, which hides the name to type.

**Observations (not 005 defects, for later):**
- Each worktree is its own project row (001 FR-002), so the features on `main` are listed again under every worktree.
- Spec Kit files are re-read only on `r`. The phase stayed `not specified yet` after the spec was written, although the agent's `working` → `idle` event had arrived.
- Herdr sessions persist. A dashboard started before an update keeps running the old code until Neovim is restarted.
- `X` leaves the empty `specforge.worktrees/` folder, which is harmless.

**SC-006:** met for start, spec, open and close. The agent start at `n` failed (finding 3) and was recovered with `A`.

**Fixes after dogfooding (2026-12-01):**

| Finding | Fix | Check |
| --- | --- | --- |
| 1 | The hint now reads `set vim.g.specforge = { agent = { kind = '<Herdr agent kind>' } } in your config`. | W6 |
| 2, 7 | Every confirmation's prompt is one short line that ends with what matters: `Start <name> from <base>?`, `Open <name>?`, `Remove worktree, type: <name>`. The full details (number, branch, base, folder, agent, or what `X` removes) are shown at the top of the dashboard while the prompt is open. | W1 (short title; details shown), W5, W6, W7 (name at the end) |
| 3 | `agent.start` that Herdr refuses with `agent_pane_busy` is sent again every 0.3 s for at most 15 s. This is the only retried error, because nothing was started; a timeout is still never retried. The contract's error table says so. While it waits, the dashboard says "the agent starts when the new shell is ready…". | W6 (two busy answers, then started), W11 (never ready: named failure) |
| 4 | The `/speckit-specify …` line is copied whenever the worktree and workspace exist, also after a partial start, and the message says so. | W11 |
| 5 | `x` asks "Remove project <name> from SpecForge (files untouched)?" before removing. Feature 001's tests answer it. | W11, `tests/observer.lua` US4 |
| 6 | The message says "done worktree" when the branch already existed, and "done branch, worktree" only when Herdr created it (`new_branch` in the action record). | W5 |
| — | While a confirmed action runs, `n`, `w`, `A` and `X` refuse with "Another action is still running". Two actions at once would otherwise share Herdr's single action token. The lock is ignored after two minutes, so a lost callback cannot block the keys. | — |

Runs after the fixes: `tests/offline.sh` 29 + 46 + 18 + 13 passed. `tests/workspaces.lua` 13/13 in each of 5 more runs, with no `sfw-` folder left in `/tmp`. `tests/herdr_live.sh` `Q-live-005 ok`, `ok (0.9.5)`. A short repeat by the maintainer (`n` with agent → `X`) is still to confirm findings 2, 3 and 7 in LazyVim.

## Independent Review 1

**Reviewer:** an independent agent with no access to the implementer's reasoning. It judged only against spec.md, plan.md, research.md, data-model.md, contracts/herdr.md, contracts/dashboard.md, quickstart.md, tasks.md, verification.md and constitution v2.0.0. Its probes used their own fake Herdr server (`tests/support.lua`) on a socket under `/tmp/sfr1-*`, with their own `XDG_STATE_HOME` and an empty `HERDR_PANE_ID`. The only real Herdr it ran was the isolated `tests/herdr_live.sh`. It did not change the repository, the registry or the maintainer's Herdr session.

**State reviewed:** `60518fa` on `005-feature-workspaces`, with a clean tree. That is the implementation `dda9b53` plus the dogfooding fixes. Runners, 2026-12-01:
- observer: 29 passed
- reader: 46 passed
- agents: 18 passed
- workspaces: 13 passed in each of 4 runs, with no `/tmp/sfw-*` left
- `tests/offline.sh`: probe blocked; 29 + 46 + 18 + 13 passed
- `tests/herdr_live.sh`: `Q-live-005 ok`, `ok (0.9.5)`

**Requirements:**
- **Met:** FR-002, FR-003, FR-004 (only while Herdr is live; see L5), FR-005, FR-006, FR-007, FR-008 (see L1–L3), FR-010, FR-011, FR-013 and FR-014, and SC-001, SC-002, SC-004 and SC-005.
- **Not met:**
  - FR-001 when the dashboard is scrolled (B3).
  - FR-009 and SC-003 when Herdr creates the worktree but the reply fails, or when a start stops before registration (B1).
  - FR-012 for `workspace.close` (B2).
- **SC-006:** met on `dda9b53`. The maintainer's repeat on `60518fa` is pending.

Checks that held up:
- the allow-list split, and the token requirement in `act`
- `main_guard` in every case
- no `force`, fetch, push, merge or branch deletion
- name cleaning, validation and the collision recheck
- the close refusals, from the fresh snapshot and `git status`
- the concurrency lock
- the `agent_pane_busy` retry: a definite refusal, consistent with constitution III, while timeouts leave the loop
- sanitization of Herdr and Git text in rows, messages and the log

**Blockers**
- **B1: A start whose `worktree.create` reply fails after Herdr made the worktree cannot be found or finished, and rerunning `n` makes a second feature (FR-009, SC-003, edge case "Interrupted start").**
  - The `register` step runs only after a successful reply. A reply timeout, a lost connection, or Neovim closing before registration leaves the worktree and workspace unregistered. The feature then has no row anywhere, although the message says "Press w on the feature to finish".
  - `n` with the same short name offers the next number.
  - Probe P1: the fake runs the real handler, then answers `{code='internal'}`. The output is `007-export-csv: nothing done; FAILED worktree: internal: reply lost. Missing now: label, registered. Press w on the feature to finish.` After `r`, the worktree exists unregistered and there is no row. `n export-csv` then offers `Start 008-export-csv from main?`.
  - W4 injects a create failure only where nothing was created.
- **B2: `workspace.close` was never validated against the installed Herdr (FR-012, constitution VII).** Research has no finding for it, and Q-live-005 never calls it. It is the only action on the main-checkout close path.
- **B3: The worktree folder in the confirmation is not visible when the dashboard is scrolled (FR-001, R6).** Since the finding 2 fix, the title shows only `Start <name> from <base>?`, and the details are rendered at the top of the buffer. With the cursor further down, they are off screen, so the developer approves a folder they never saw. Probe P9 (30-line window, cursor on the 60th feature): `window top line 349; worktree folder visible: false`. The same applies to `w`'s branch and worktree lines.

**Limitations**
- **L1:** the busy-agent check for `X` runs before the typed-name prompt and is not repeated. In P3, an agent turned `working` while the prompt was open, and `worktree.remove` was still sent.
- **L2:** `X` deletes git-ignored files in the worktree without listing them. `git worktree remove` without `--force` removes an ignored `.env` with exit 0.
- **L3:** `X` on a feature with no linked worktree closes any workspace that carries its label, including a hand-labelled main-checkout workspace, perhaps the one running the dashboard (P5). US4 scenario 4 allows this, but FR-010 says the repository parent is never closed. The code does not check for its own `HERDR_PANE_ID`. This is for the maintainer to decide.
- **L4:** after a partial start, `n` with the same short name starts the next number (P2). The message says to press `w`, but the edge case says "running the same action again finishes the missing steps".
- **L5:** a reserved feature is listed only while Herdr is live. This is a recorded deviation that keeps 001 FR-008.
- **L6:** the quickstart's four expected limitations hold as written.

**Notes**
- **N1:** the action token is cooperative: any code can call `begin_action()`. "A code path that is not an action cannot call one" overstates this.
- **N2:** the `agent_pane_busy` budget counts only the 0.3 s waits, not the request time. It can run past 15 s, and past the 2-minute lock.
- **N3:** after a create reply failure where Herdr did create the worktree, the outcome is `failed` and the message says "nothing done". A double period appears: "…to finish.. Next step copied".
- **N4:** the contract gives `herdr.act(method, params, cb)`, but the code uses `act(method, params, token, cb)`. The contract also says `workspace.close` is for the main checkout only, but the code uses it for features with no worktree too.
- **N5:** Q-live-005 does not exercise a successful `agent.start` or `agent_pane_busy`.
- **N6:** `project_agents` keys must be canonical paths. A `~/…` key never matches, and nothing says so.
- **N7:** folder paths in the confirmation details and in `open_plan` are not sanitized. A newline in a path would break `nvim_buf_set_lines` (the 004 B2 class).
- **N8:** "Runs after the fixes" does not name the tested commit (constitution VI).

**Verdict:** changes needed. B1, B2 and B3 are small and local. The integration boundary, step runner, refusals, isolation, sanitization and the offline and live runs held up.

### Fixes after Review 1

Decisions by the maintainer (2026-12-02):
- **L3:** `X` never closes a workspace that is not a linked worktree's. On a feature in the main checkout, or with no worktree, it only removes the feature's label. US4 scenario 4 was changed to match.
- **L5:** accepted as a limitation: a reserved feature is listed only while Herdr is live.

| Finding | Fix | Check |
| --- | --- | --- |
| B1, L4 | After a failed start or open, the re-read registers the worktree if it exists at the confirmed folder, and the message says "the worktree exists although Herdr's reply failed". `n` with the short name of an existing feature offers "Open <name>", which finishes it through `w`'s flow, before "Start <next> as a new feature". | W12 (the fake runs `worktree.create`, then answers an error; registered; `n export-csv` finishes 007, and no 008 is made) |
| B2 | `workspace.close` is no longer used and was taken off the allow-list (L3). The label removal it was replaced with (`workspace.report_metadata` with a `null` token) is now checked live: Q-live-005 step 2b clears the label and sets it again. | `tests/herdr_live.sh`, W7 |
| B3 | While a confirmation is open, the dashboard scrolls to its top line, where the details are, and puts the view and cursor back afterwards. | W12 (12-line screen, scrolled to the end: top line 1 while the prompt is open, then restored) |
| L1 | `X` re-reads the snapshot and `git status` after the name is typed, and refuses with "(changed while the prompt was open)". | W12 |
| L2 | `X` lists git-ignored items (except SpecForge's own `.specify/feature.json`) in the confirmation: "Also deleted: N git-ignored items: …". | W12 |
| L3 | See the decision above. | W7 (`Remove label, type: 004-d`; only `workspace.report_metadata` with `null`; workspace still open) |
| N1, N4 | The contract gives the real signature, `act(method, params, token, cb)`, and says the token guards against mistakes only. | — |
| N2 | The `agent_pane_busy` budget is measured with `vim.uv.now()`, requests included. | W6, W11 |
| N3 | Wording for a reply failure where the worktree exists (see B1). The double period is gone. | W12 |
| N6 | `project_agents` keys are compared as canonical paths, so `~/…` and symlinked keys match. | — |
| N7 | Confirmation detail lines are stripped of escapes and control characters, keeping their alignment, and capped at 300 characters. | W1, W5, W6 (details checked through the same path) |
| N8 | The runs below name their commit. | — |
| N5 | Not changed: a successful live `agent.start` needs a real agent program. `agent_pane_busy` is known from dogfooding. | — |

Runs after the fixes, on the working tree that became the commit recorded below: `tests/offline.sh` 29 + 46 + 18 + 14 passed. `tests/workspaces.lua` 14/14 in each of 5 more runs, with no `sfw-` folder left. `tests/herdr_live.sh` `Q-live-005 ok`, `ok (0.9.5)`.

**Tested commit:** `b170d39` (2026-12-02).

## Independent Review 2

**Reviewer:** an independent agent with no access to the implementer's reasoning. Per constitution v2.0.0 this was a confirmation-only review: it checked each Review 1 item and looked for regressions only in the code the fixes changed (`git diff 60518fa b170d39`). Its probes used the fake Herdr server on sockets under `/tmp/sfr2-*`, with their own `XDG_STATE_HOME` and an empty `HERDR_PANE_ID`. The only real Herdr it ran was the isolated `tests/herdr_live.sh`. It touched no repository file, registry or Herdr session of the maintainer.

**State reviewed:** `c697097` (fixes in `b170d39`). Runners, 2026-12-02:
- `tests/offline.sh`: 29 + 46 + 18 + 14 passed
- `tests/workspaces.lua`: 14/14 in each of 3 more runs, with no `/tmp/sfw-*` left
- `tests/herdr_live.sh`: `Q-live-005 ok`, `ok (0.9.5)`, including step 2b

| Review 1 item | Status | Evidence |
| --- | --- | --- |
| B1 | resolved | **P1:** the reply is lost after a real create. Before: unregistered, no row, and `n` offered 008. After: registered, one row, and the message says "the worktree exists although Herdr's reply failed". `n export-csv` offers `Open 007-export-csv`. **P1b:** the server stops right after the create; the worktree is registered anyway. **P1c:** a worktree left unregistered is finished through Open, and no 008 is made. |
| B2 | resolved | `workspace.close` is gone from `herdr.ACTIONS` and from `lua/`. Clearing a token with null passes live in step 2b. In the fake, other tokens survive. |
| B3 | resolved, with regression R1 | **P9:** before, top line 349 and the folder not visible. After, top line 1 and the folder visible. For `w`, the Branch and Worktree lines are visible, and the top line goes back to 349 afterwards. |
| L1 | resolved | **P3** and **P3b:** an agent turning `working`, or a file created, while the prompt is open leads to a refusal with "(changed while the prompt was open)", and nothing is sent. |
| L2 | resolved | The confirmation shows `Also deleted: 2 git-ignored items: .env, build/`. |
| L3 | resolved, consistent | **P5** and **P5b:** only `report_metadata` with null is sent, and the workspace stays open. The spec, contract and quickstart agree. |
| L4 | resolved | **P2:** `n` with the same name offers `007-export-csv exists. Open it?`, and no 008 is made. An explicit new start still works. |
| L5 | accepted | Unchanged, as decided. |
| N2, N3, N6, N7 | resolved | Code review and P1, W1, W5 and W6. |

**Regressions**
- **R1 (from the B3 fix, `with_details`):** after a confirmation closes, the cursor lands on a different row. That breaks `contracts/dashboard.md` ("keeps the cursor on the same feature").
  - `winsaveview()` is taken after `render()` has put the detail lines at the top. The restore then uses a `lnum` that is too large by the number of detail lines.
  - Examples: `w` on `002-b` then Cancel leaves the cursor on `003-reports`. `X` then Escape leaves it on the Workspace row. In P9b, `lnum` goes from 349 to 355.
  - No action runs unseen, because every confirmation names its feature, but the next key acts on the row below.
  - Fix: save the view before rendering the details, or restore by row id. W12 checks only `line('w0')`.
- **Wording note:** FR-010 says SpecForge "never closes or labels" the repository parent. After decision L3 it removes a feature label from the main-checkout workspace, so FR-010 could say "never closes it, and only removes a feature label from it".

No other regression was found in the changed paths.

**Verdict:** B1, B2 and B3 are resolved, and L1–L4 work as described. Recommendation: **accept, conditional on fixing R1** (save the view before rendering, and have W12 check the cursor's row). Otherwise, accept with R1 recorded as a known limitation. There is no third review.

### Fix after Review 2 (follow-up task, maintainer decision: option 1)

| Item | Fix | Check |
| --- | --- | --- |
| R1 | `with_details` saves the window view before the detail lines are rendered, so the restored cursor line matches the buffer after they are removed. | W12: after `X` and Escape in a scrolled dashboard, the cursor is on the same feature; after `w` and Cancel on `002-b`, it stays on `002-b`. On the unfixed `dashboard.lua` the check fails with `003-reports`, as Review 2 found. |
| FR-010 wording | "SpecForge never closes that workspace, and never labels it. Its only change there is removing a feature's label when the developer closes that feature (US4 scenario 4, maintainer decision after Review 1)." | — |

Runs: `tests/offline.sh` 29 + 46 + 18 + 14 passed. `tests/workspaces.lua` 14/14 in 3 more runs, with no `sfw-` left. `tests/herdr_live.sh` `Q-live-005 ok`, `ok (0.9.5)`.

**Tested commit:** `1e832e4` (2026-12-02).

## Maintainer decision

**Accepted** by the maintainer on 2026-12-02, after dogfooding (and its repeat run on `60518fa`), Review 1 and Review 2. The final tested state is `1e832e4`. The listed limitations are approved:
- the four expected limitations in the quickstart (R1, R3, R5, R8)
- Review 1 L5: a feature with a branch but no spec folder yet is listed only while Herdr is live (keeps 001 FR-008)
- Review 1 L3, decided rather than left open: on a feature with no linked worktree, `X` only removes the label and never closes the workspace (US4 scenario 4 and FR-010 amended)
- Review 1 N5: a successful `agent.start` and `agent_pane_busy` are not exercised by the live test, only by the fake server and dogfooding
- dogfooding observations, for later slices: features from `main` repeat under each worktree; Spec Kit files are re-read only on `r`.

No third review. The branch is merged into `main`.

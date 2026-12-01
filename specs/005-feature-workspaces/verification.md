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

*Left empty for the verifier.*

## Independent Review 2

*Left empty for the verifier.*

## Maintainer decision

*Left empty for the maintainer.*

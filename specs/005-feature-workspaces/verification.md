# Verification: Feature Workspaces

## Implementer record (T028)

**Tested state:** the implementation of T001–T027 in the working tree on branch `005-feature-workspaces`, on top of `c32345a` (2026-12-01). It was not yet committed when these runs were made. Record the commit hash here when it is committed, before Review 1.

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

*To be done by the maintainer: the quickstart's dogfooding steps 1–4 in SpecForge itself.*

## Independent Review 1

*Left empty for the verifier.*

## Independent Review 2

*Left empty for the verifier.*

## Maintainer decision

*Left empty for the maintainer.*

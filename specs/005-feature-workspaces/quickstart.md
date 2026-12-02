# Validation guide: Feature Workspaces

## Prerequisites

- Neovim 0.12.2 on macOS, and `git`.
- Herdr 0.9.5 or later, for Q-live-005 and dogfooding only. The headless suite uses the fake server from 004.

## Run

```sh
nvim --headless --clean -l tests/workspaces.lua   # fake Herdr server + scratch git repos
tests/offline.sh                                   # all suites with the internet blocked (adds workspaces.lua)
tests/herdr_live.sh                                # real Herdr, isolated HOME; adds Q-live-005
```

Each command exits with a nonzero status when it fails.

## Headless cases (`tests/workspaces.lua`)

The 004 fake server is extended to handle the action methods of the [contract](contracts/herdr.md). Its `worktree.*` handlers run real `git worktree` commands in the scratch repository, so Git's state is real. It records every request.

**Fixture:** a scratch repository using the SpecForge layout, registered through Feature 001's registry:
- spec folders `001-…` to `004-…` on `main`
- branches `003-reports` (no worktree) and `006-later` (no spec)
- `vim.g.specforge.worktree_dir` inside the test's temporary folder.

**Cases:**
- **W1:** `n` on the project, type `Export CSV!`, choose Start.
  - **Expect:** the name `export-csv` is offered and the number is 007 (branch `006-later` counts).
  - The fake server receives exactly one `worktree.create` with `branch=007-export-csv`, `base=main` and the configured path, then `report_metadata` with the token, then `workspace.focus`.
  - `feature.json` in the worktree names `specs/007-export-csv`.
  - The worktree is registered, and the dashboard shows `007-export-csv  not specified yet` and `Workspace … complete`.
  - **Covers:** FR-001–FR-005, FR-011, SC-001.
- **W2:** cancel at the name prompt, then cancel at the confirmation.
  - **Expect:** no request other than reads. Git branches and worktrees are unchanged, and a `cancelled` record is logged.
  - **Covers:** FR-001.
- **W3:** after W1, create `specs/007-export-csv/spec.md` in the worktree and refresh. Then point `feature.json` at `specs/008-other`.
  - **Then:** set the workspace's `specforge_feature` token to `999-other` by hand, refresh, and press `w` twice: first choose `Keep label`, then `Replace label`.
  - **Expect:** one row for the feature, with its artifact phase. Then the `feature.json` mismatch warning. Then the label warning `label "999-other" does not match branch 007-export-csv`.
  - With `Keep label`, `w` sends only `workspace.focus`, and the token stays `999-other`. With `Replace label`, it sends `report_metadata` with `007-export-csv`, then `workspace.focus`.
  - **Covers:** FR-003, FR-004, FR-010, SC-002.
- **W4:** run three times, failing once after each step of a start: `worktree.create`, `report_metadata` and `workspace.focus`. Each time, rerun the action, then press `w` once more.
  - **Expect:** after a `worktree.create` failure, the start reports `failed`, nothing exists, and pressing `n` again with the same name offers the same number and completes. The other two failures report `partial`, and the dashboard names the missing parts. For example, after the label failure it shows `missing: label`.
  - For the `partial` cases: the first `w` sends only the calls for the missing parts, then `workspace.focus`. For example, after the label failure it sends `report_metadata` and `workspace.focus`. The second `w` sends only `workspace.focus`.
  - There is never a second branch, worktree or workspace.
  - **Covers:** FR-005, FR-006, FR-009, SC-003.
- **W5:** `w` on `003-reports`, which has a branch and no worktree, and on `002-…`, which has no branch.
  - **Expect:** for 003, `worktree.create` with the existing branch and no new branch.
  - For 002, the dialog says the branch will be created from the base, then the same steps follow.
  - **Covers:** FR-006, US3.
- **W6:** start with an agent configured as `{kind='testagent', args={'--x'}}`. Then `A` on the feature. Then an unsupported kind.
  - **Expect:** `agent.start` goes to the root pane, then `tab.create` and `agent.start` go to the new pane. The unsupported kind leaves the workspace in place and names the failure.
  - With no agent configured, `A` and "Start with agent" are not offered.
  - **Covers:** FR-007, US2.
- **W7:** `X` with an untracked file, then with a `blocked` agent in the workspace, then clean and idle (typing the name), then `X` on the main checkout's own labelled workspace.
  - **Expect:** refused, with the file listed. Refused, with the agent named.
  - The clean case sends one `worktree.remove` without `force`: the worktree is gone, the branch is kept and the registry record is removed.
  - On the main checkout only the label is removed (`workspace.report_metadata` with a `null` token). The workspace stays open, and its folder is untouched.
  - **Covers:** FR-008, SC-005.
- **W8:** names typed or found that are unsafe: `../x`, a 300-character name, control characters, and a branch name containing ESC.
  - **Expect:** they are cleaned or rejected before any request is sent. Shown names are sanitized.
  - **Covers:** FR-011.
- **W9:** Herdr is absent, then incompatible.
  - **Expect:** `n`, `w`, `A` and `X` say they need Herdr, and nothing is created. The 004 cases A7 and Feature 001's O1–O3 still pass.
  - **Covers:** FR-013.
- **W10:** across W1–W9.
  - **Expect:** action methods appear only inside confirmed actions, and calling `herdr.act` without an action token raises an error.
  - The main checkout's `git status` and HEAD never change, and no fetch, push or branch deletion happens (the fake Git has no remote).
  - `actions.jsonl` has one line per action, with no agent text.
  - **Covers:** FR-010, FR-012, FR-014, SC-004.

## Q-live-005 (`tests/herdr_live.sh`, boundary test)

On the isolated headless server, with a scratch repository:
1. `worktree.create` with an explicit path creates the branch, the worktree and one workspace, and the snapshot shows `worktree.checkout_path`.
2. `workspace.report_metadata` sets `specforge_feature`, and the snapshot shows it.
3. `worktree.open` on the same path returns the same workspace.
4. `tab.create`, then `agent.start` with an unsupported kind, returns `unsupported_agent_kind`.
5. `worktree.remove` refuses a dirty worktree and the main checkout, then removes a clean one and keeps the branch.

## Dogfooding (SC-006)

1. In SpecForge's dashboard, inside Herdr, press `n` on SpecForge, enter a short name, and choose "Start with agent" with your configured agent.
2. In the new workspace, paste the copied `/speckit-specify …` line and write the spec. Check in the dashboard that the feature moves from "not specified yet" to its phase, and that the agent sits under it with `[label]`.
3. Press `w` on an older feature, for example 004, and check that it opens in its own workspace.
4. When a feature is merged, press `X` on it, type its name, and check that the worktree and workspace are gone and the branch is still there.
5. Record the findings in `verification.md`.

## Expected limitations (stated before review)

- A missing agent program is not an error in Herdr 0.9.5. The agent shows as starting with state `unknown` (R3).
- If no workspace is open for the main checkout, Herdr opens one as the repository parent (R1).
- A branch created by another tool between the collision check and `worktree.create` would be checked out instead of created (R5).
- A worktree never opened through Herdr can be closed only after `w` has opened it once (R8).

# Research: Feature Workspaces

Date: 2026-12-01. Every Herdr finding below was checked against **Herdr 0.9.5** (API protocol 22): first in `herdr api schema --json`, then live on a headless `herdr server` under a temporary `HOME` with scratch Git repositories. The maintainer's own Herdr session was never touched.

## R1 — Who creates the worktree: Herdr or Git?

- **Findings (live):**
  - `worktree.create {cwd, branch, base, path, label, focus}` runs `git worktree add`, creates the branch from `base` when it does not exist, and opens one workspace whose root pane runs in the worktree. It returns `workspace`, `tab`, `root_pane` and `worktree`.
  - When the branch already exists, the same call checks it out and creates no branch. `base` is then ignored.
  - With no `path`, the worktree goes to `~/.herdr/worktrees/<repo>/<branch>`. A given `path` is used as is.
  - The source must be the main checkout. With a linked worktree as `cwd`, it fails with `linked_worktree_source`. `cwd` and `workspace_id` are mutually exclusive.
  - **Side effect:** if no workspace is open for the main checkout, Herdr opens one as the "repo parent" (label = repository name). If one is open, Herdr reuses it and opens nothing else.
  - `worktree.open {cwd, path, label}` opens a workspace for an existing worktree, including one made by plain `git worktree add`. If a workspace is already open for it, it returns that workspace. After `worktree.open`, the worktree counts as Herdr-managed.
  - `worktree.open {branch}` for a branch with no worktree fails with `worktree_not_found`.
  - `worktree.remove {workspace_id}` removes the worktree, closes its workspace and keeps the branch. With modified or untracked files it fails with `dirty_worktree_requires_force`. For the main checkout it fails with `not_linked_worktree`. For a workspace Herdr did not create or open from a worktree, it fails with `not_linked_worktree`.
  - Snapshot workspaces carry `worktree.{checkout_path, repo_root, is_linked_worktree}` for Herdr-managed worktrees only.
- **Decision:** use Herdr's worktree methods (`worktree.create`, `worktree.open`, `worktree.remove`), always with an explicit `path`. SpecForge itself runs Git only to read.
- **Rationale:**
  - One published call creates the branch, the worktree and the workspace together, so they are never half-made between two tools.
  - Herdr groups the workspace under its repository, which also settles dogfooding note F2 from 004.
  - `worktree.remove` has its own refusal for dirty worktrees, which backs up SpecForge's own check (FR-008).
- **Alternatives considered:** `git worktree add` plus `workspace.create {cwd, env}`. This would avoid the parent-workspace side effect and allow environment variables in the pane. But Herdr then does not manage the worktree, `worktree.remove` refuses it, and SpecForge would have to write to Git itself.
- **Spec change:** FR-010 now allows the repository parent workspace that Herdr opens for the main checkout when none is open.

## R2 — Labels

- **Findings:** `workspace.report_metadata {workspace_id, source, tokens}` with `tokens = {specforge_feature = "<feature name>"}` returns `ok`, and the token shows up in the next snapshot. A `null` value clears a token. The `label` param of `worktree.create` and `worktree.open` sets the workspace's display name only.
- **Decision:**
  - Set the display label to the feature name.
  - Set the token `specforge_feature` to the full feature name (for example `005-export-csv`), with `source = "specforge"`.
  - SpecForge never clears or changes a token on a workspace it did not just create or open for the selected feature.
- **Rationale:** the token is Feature 004's placement label (004 research R6). A full name is unambiguous when two features share a number prefix.

## R3 — Starting an agent without naming one

- **Findings:**
  - `agent.start {name, kind, pane_id, args, timeout_ms}` starts a Herdr agent kind in an existing pane and returns `agent_started` with `argv` and `launch_pending`.
  - `kind` must be one of Herdr's agent manifests. 0.9.5 bundles `pi`, `claude`, `codex`, `gemini`, `cursor` and more, and users can add their own. Any other kind gives `unsupported_agent_kind`.
  - When the program is missing, the call still succeeds and the agent stays `launch_pending` in state `unknown`.
  - `tab.create {workspace_id, cwd}` gives a fresh pane for a later "start agent".
- **Decision:**
  - The developer configures `vim.g.specforge.agent = { kind = '<manifest>', args = { … } }`, optionally overridden per project in `vim.g.specforge.project_agents[<main checkout path>]`. There is no default.
  - On start, the agent runs in the root pane that `worktree.create` returns.
  - "Start agent" later opens a new tab in the feature's workspace and starts the agent in its pane.
  - SpecForge sends no input afterwards (FR-007).
- **Rationale:** Herdr's manifests are already the tool-neutral list of agents. SpecForge only passes the name through, so the core names no vendor (constitution VII).
- **Alternatives considered:**
  - Typing a shell command into the pane with `pane.send_text`. Rejected because it sends input to a pane, the same kind of action FR-007 forbids towards agents.
  - A command string run by SpecForge. Rejected because Herdr would not see the program as an agent until it reports itself.
- **Limitation:** a missing agent program is not reported as an error. The dashboard shows the agent as "starting" while Herdr reports `launch_pending`.

## R4 — Making Spec Kit use the reserved name

- **Findings (Spec Kit 1.4.0, installed):**
  - `/speckit-specify` picks its folder name itself (the next sequential number among `specs/` in that checkout), unless `SPECIFY_FEATURE_DIRECTORY` is given "via environment variable, argument, or configuration". It then writes `.specify/feature.json`.
  - The scripts behind `/speckit-plan` and `/speckit-tasks` resolve the feature from `SPECIFY_FEATURE_DIRECTORY`, then from `.specify/feature.json`.
  - `.specify/feature.json` is ignored by Git (`.specify/.gitignore`).
- **Decision:**
  - After the worktree exists, SpecForge writes `.specify/feature.json` = `{"feature_directory": "specs/<feature name>"}` in the new worktree. Before writing, it checks with `git check-ignore` that the file is ignored there, and otherwise skips the write with a warning (FR-010).
  - SpecForge copies the next step into the unnamed register and shows it in a message: `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<feature name> <description>`.
  - The dashboard flags a mismatch when the worktree's `.specify/feature.json` names a folder other than the branch's feature name (FR-003).
- **Rationale:** without input to the agent, the developer's first prompt is the only reliable channel, so the copied text makes the right one the easy one. The flag catches it when they forget.
- **Alternatives considered:** a `SPECIFY_FEATURE_DIRECTORY` environment variable in the pane. Rejected because `worktree.create` takes no `env`, and agents do not reliably read it.

## R5 — Next feature number

- **Decision:**
  - Read the numbering form from `.specify/init-options.json` (`feature_numbering`, else the deprecated `branch_numbering`, else sequential).
  - For sequential numbering, the number is 1 + the highest `NNN` found in:
    - the `specs/` folder names of every registered checkout of the same repository (same `git rev-parse --git-common-dir`)
    - local branch names (`git for-each-ref refs/heads`)
    - the branches in `git worktree list --porcelain`.
  - It is padded to three digits.
  - For timestamp numbering, the prefix is the current `YYYYMMDD-HHMMSS`.
- **Collision check:** just before `worktree.create`, SpecForge checks again that no branch, worktree or registered spec folder uses the name or number. `worktree.create` with an existing branch would silently check it out (R1), so this check is required.
- **Rationale:** branches catch features started elsewhere that have no spec yet. Unregistered checkouts are not read (constitution V); their branches are still visible through Git.
- **Limitation:** a branch created by another tool in the moment between the check and the call would be checked out, not created. With one developer this is unlikely, and the confirmation names the branch.

## R6 — Worktree location and approval

- **Findings:** Feature 001 has no stored list of approved roots. Each checkout is approved by registering it (manually or by discovery), and each worktree is its own project entry (001 FR-002).
- **Decision:**
  - The default folder is `<parent of main checkout>/<repo name>.worktrees/<feature name>`. It can be changed with `vim.g.specforge.worktree_dir`, a folder under which `<repo name>/<feature name>` is used.
  - The confirmation shows the absolute folder, and confirming it approves it. SpecForge registers the new checkout right after creation (`registry.add`).
  - The folder must not already exist, must not be inside another registered checkout (that would add untracked files there), and its parent must be writable.
- **Rationale:** a sibling folder keeps the main checkout's `git status` clean. Registration through the confirmation matches 001's manual registration.
- **Alternatives considered:**
  - Herdr's default `~/.herdr/worktrees`. Rejected because it is hidden and outside the developer's project folders.
  - A nested `.worktrees/` inside the checkout. Rejected because it shows as untracked unless ignored, and so changes the main checkout.

## R7 — Base branch

- **Decision:** the default base is the main checkout's `origin/HEAD` target as recorded locally (`git symbolic-ref -q refs/remotes/origin/HEAD`, shortened to the local branch name). If there is none, it is `main` or `master` if it exists, else the main checkout's current branch. The confirmation can change it. There is never a fetch.
- **Rationale:** SpecForge has no remote yet. This works offline and matches FR-010.

## R8 — Closing a workspace

- **Decision:** checks, in order:
  1. The feature has a Herdr-managed linked worktree. For the main checkout, only `workspace.close` of a workspace carrying the feature's label is offered.
  2. No agent in that workspace is `working` or `blocked`, according to a fresh snapshot.
  3. `git status --porcelain=v1 -uall` in the worktree is empty. Otherwise the first 10 paths and a count are shown.
  4. The developer confirms explicitly: they must type the feature name.

  Then `worktree.remove {workspace_id, force=false}`, and the worktree's registry record is removed. `force` is never sent.
- **Rationale:** double protection (SpecForge's check and Herdr's own dirty-worktree refusal). The branch stays, as Herdr does by default.
- **Limitation:** a worktree that was never opened through Herdr cannot be closed until "open in workspace" has opened it once. The message says so.

## R9 — Recovery and repeat safety

- **Decision:**
  - SpecForge keeps no state of its own for features in progress. Each action first reads Git (branch, worktrees) and a fresh Herdr snapshot, then does only the missing steps, in a fixed order:
    1. branch and worktree: `worktree.create` if the branch is missing, or if it exists with no worktree
    2. workspace: `worktree.open`
    3. label: `report_metadata`
    4. Spec Kit setting: `feature.json`
    5. focus: `workspace.focus`.
  - The same check builds the dashboard's "missing" list (FR-005).
- **Rationale:** a re-read state cannot go stale (constitution III, as in 004 R2), and `worktree.open` already returns the existing workspace.

## R10 — Action log

- **Decision:**
  - One JSON line per action in `stdpath('state')/specforge/actions.jsonl`, with these fields:
    - `time`
    - `session` (the Herdr socket path and Neovim's process ID)
    - `action`
    - `authorized_by` (how the developer authorized it, for example a confirmed dialog or a typed name)
    - `project` (main checkout path)
    - `feature`
    - `steps` (name and result for each step)
    - `result`.
  - Herdr error messages are stored shortened and sanitized (004 R10). There is no agent output, environment or tokens other than `specforge_feature`.
  - The file is append-only. The plan sets no rotation, because a few lines per day are expected.
- **Rationale:** FR-014 and constitution IV's audit record, which must identify the action, the session, the decision (`result`) and the authorizing person. Neovim's state directory, as for the registry.

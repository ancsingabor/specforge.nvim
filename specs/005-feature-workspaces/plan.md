# Implementation Plan: Feature Workspaces

**Feature** 005-feature-workspaces · **Date** 2026-12-01 · [Specification](spec.md)

## Summary

From the dashboard, a feature is started as one branch, one worktree, one Herdr workspace and one `specforge_feature` label. It can then be opened, given an agent and closed again.

- **Herdr does the writing:** `worktree.create` makes the branch, the worktree and the workspace in one call, always with an explicit folder. `worktree.open` and `worktree.remove` cover the rest. SpecForge runs Git only to read.
- **No hidden state:** every action re-reads Git and a fresh snapshot, then runs only the missing steps. Repeating an action is therefore safe, and an interrupted start is finished by `w`.
- **Spec Kit handoff:** SpecForge writes the git-ignored `.specify/feature.json` in the new worktree and copies the next step, `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> …`. The dashboard flags a mismatch.
- **Tool-neutral agents:** an agent is any Herdr agent manifest the developer configures. There is no default, and SpecForge sends the agent no input.
- **Verification:** every new Herdr capability was checked live against 0.9.5 on an isolated server ([research](research.md)).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2 on macOS, bundled APIs only (`vim.uv`, `vim.system` for read-only `git`, `vim.json`, `vim.ui.input` and `vim.ui.select`). No new dependency. |
| Herdr | TUI 0.9.5, protocol 22, minimum 0.9.5 (unchanged). Eight action methods are added to the allow-list behind an action token. See the [Herdr contract](contracts/herdr.md). |
| Spec Kit | 1.4.0. `.specify/feature.json` and `SPECIFY_FEATURE_DIRECTORY`, as read by its scripts (R4). |
| Storage | New: `stdpath('state')/specforge/actions.jsonl` (R10). New worktrees are recorded in Feature 001's registry. See the [data model](data-model.md). |
| Configuration | `vim.g.specforge.agent`, `vim.g.specforge.project_agents` and `vim.g.specforge.worktree_dir`, all optional. |
| Validation | `tests/workspaces.lua` (W1–W10) uses the 004 fake server, extended so its `worktree.*` handlers run real `git` in scratch repositories. Q-live-005 is added to `tests/herdr_live.sh`. Then dogfooding. See the [validation guide](quickstart.md). |
| Performance | Starting a feature takes about 1 s (measured `worktree.create` ≈ 0.3 s, plus a few Git reads). A dashboard refresh adds two Git reads per repository. |
| Scale | A few repositories, up to about 10 feature worktrees each. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. SpecForge writes no spec artifacts. | Only the git-ignored `feature.json` in a new worktree is written, and only after `git check-ignore` confirms it is ignored. "Not specified yet" is a phase value, not a derived text. |
| II — local-first | Pass. Herdr and Git are local. | No fetch or push. The base is a local branch. Works offline (the offline suite runs W1–W10). |
| III — deterministic coordination | Pass. Workspace state is separate from phase. | Every action starts from fresh Git and snapshot reads. A timeout leads to a re-read, never an automatic retry. A partial result is reported step by step. |
| IV — bounded autonomy | Pass. Every action is started by the developer and confirmed. | Action methods need an action token, so no other code path can change Herdr. Close needs the feature name typed. `force` is never sent. `actions.jsonl` records the action, feature, steps and result. |
| V — isolation and security | Pass. This slice delivers "concurrent features use isolated workspaces". | The folder is confirmed and then registered. Folders inside another checkout are refused. Git is read only in registered checkouts. Names are validated before use. Herdr and Git text is sanitized. Tests use scratch repositories, a fake server and an isolated `HOME`. |
| VI — evidence-based completion | Pass. Two-review budget. | W1–W10, Q-live-005 and dogfooding map every FR and SC. Expected limitations are stated in advance. |
| VII — replaceable integrations | Pass. Only Herdr's socket API and Git's CLI are used. | The contract is extended, and every method was verified live on 0.9.5. Agents are Herdr manifests named by configuration. No vendor is in the core. |
| VIII — incremental delivery | Pass. One slice, dogfooded by starting the next SpecForge feature with it. | One new module and changes to existing ones. No daemon, and no state of its own besides the log. |

There are no violations, so Complexity Tracking is omitted.

**Spec changes from validation:**
- FR-010 now allows the "repo parent" workspace that Herdr opens for the main checkout when none is open (R1).

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Herdr contract](contracts/herdr.md) · [Dashboard changes](contracts/dashboard.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/workspaces.lua`** (new):
  - reading a repository (common dir, branches, worktrees, base, numbering)
  - the next number and name checks (R5)
  - the feature workspace status (data model)
  - the four actions as ordered step lists that run only the missing steps
  - writing `feature.json` (R4), the close checks (R8) and the action log (R10).
- **`lua/specforge/herdr.lua`:**
  - split the allow-list into read and action methods
  - add `act(method, params, token, cb)` and `begin_action()` / `end_action()`
  - validate the new result shapes.
- **`lua/specforge/agents.lua`:** add a checkout's reserved feature to its feature list for placement (data model).
- **`lua/specforge/observer.lua`:** add the reserved feature row with phase "not specified yet" (FR-004).
- **`lua/specforge/dashboard.lua`:**
  - the keys `n`, `w`, `A` and `X`, and the confirmation dialogs
  - the `Workspace` row and the mismatch warning
  - the new hint line
  - a re-read after each action.
- **`lua/specforge/registry.lua`:** no change. `add` and `remove` are reused.
- **`tests/workspaces.lua`** (new): W1–W10, and the fake server's action handlers.
- **`tests/herdr_live.lua`:** Q-live-005.
- **`tests/offline.sh`:** also run `tests/workspaces.lua`.
- **`VISION.md`:** renumber the later slices: Human Inbox 006, Evidence Hooks 007 (spec clarification 1).

**Order:**
1. `workspaces.lua` reads, naming and status, with W8 and the status parts of W4 and W5.
2. The `herdr.lua` action boundary, and the fake server handlers (W10's token check).
3. The actions in order: start (W1, W2, W4), open (W5), agent (W6), close (W7).
4. Dashboard rows, the reserved feature and placement (W3, W9).
5. Q-live-005, the offline suite and VISION.md.
6. Dogfooding (SC-006).

# Data model: Feature Workspaces

Everything here is derived when it is needed, from Git and a fresh Herdr snapshot ([research](research.md) R9). The only new stored data are the action log (R10) and the registry records of new worktrees, which use Feature 001's existing format.

## Feature name

| Field | Rule |
| --- | --- |
| `number` | Sequential: three or more digits, 1 + the highest in use (R5). Timestamp: `YYYYMMDD-HHMMSS`. |
| `short_name` | `^[a-z0-9]+(-[a-z0-9]+)*$`, 1–40 characters. Typed input is cleaned before it is offered: lowercase, runs of other characters become `-`, leading and trailing `-` removed, then cut to 40 characters. Empty after cleaning means rejected. |
| `name` | `<number>-<short_name>`. It is used unchanged as the branch name, the worktree folder's last part, the workspace display label, the `specforge_feature` token and `specs/<name>`. |

**Validation:** `name` must satisfy Feature 001's feature folder rule (`observer.is_feature_dir_name`). It must not be used by any local branch, worktree branch or `specs/` folder in a registered checkout of the same repository. The second check runs again just before creation (R5).

## Repository

The main checkout and all its linked worktrees, identified by `git rev-parse --git-common-dir` (made absolute).

| Field | Source |
| --- | --- |
| `main_checkout` | The first entry of `git worktree list --porcelain` |
| `branches` | `git for-each-ref --format=%(refname:short) refs/heads` |
| `worktrees[]` | `{path, branch}` from `git worktree list --porcelain` |
| `base_default` | R7 |
| `numbering` | `.specify/init-options.json` of the main checkout (R5) |
| `agent_config` | `vim.g.specforge.project_agents[main_checkout]`, else `vim.g.specforge.agent`, else none (R3) |

## Feature workspace

One per feature name, within a repository. Each part is present or missing:

| Part | Present when |
| --- | --- |
| `branch` | `name` is in `branches` |
| `worktree` | a `worktrees[]` entry has `branch == name`. Its path is the feature's checkout. |
| `workspace` | a snapshot workspace has `worktree.checkout_path` equal to that path (after resolving `/private` and symlinks) |
| `label` | that workspace's `tokens.specforge_feature == name`. A different token is not "missing": it is `label_mismatch`, and SpecForge replaces it only when the developer chooses to (spec edge case; FR-010) |
| `registered` | the worktree path is in Feature 001's registry |

**Derived status:**
- `complete`: all five parts are present.
- `none`: no part is present.
- `partial`: anything else. Missing parts are listed in this fixed order: branch, worktree, workspace, label, registered.

**Mismatch flags:**
- the worktree's `.specify/feature.json` names a folder other than `specs/<name>` (spec FR-003)
- the workspace's `specforge_feature` token is not `name` (spec edge case "A label set by hand disagrees"). The label still decides placement, as in Feature 004.

### Transitions (actions)

| From | Action | Steps run (only the missing ones, in order) | To |
| --- | --- | --- | --- |
| none | Start feature | `worktree.create` (branch and worktree), register, `report_metadata`, write `feature.json`, optional `agent.start`, `workspace.focus` | complete |
| partial or none (existing feature) | Open in workspace | `worktree.create` with an existing branch, or a new one from the confirmed base if absent → or `worktree.open` → register → `report_metadata` → `workspace.focus` | complete |
| complete | Open in workspace | `workspace.focus` only | complete |
| complete | Start agent | `tab.create` → `agent.start` | complete |
| complete | Close workspace | checks (R8) → `worktree.remove` → unregister | branch only |

A failed step stops the action. The status is then re-read and shown (FR-009).

## Reserved feature (dashboard)

A checkout whose current branch is a valid `name` and that has no `specs/<name>` folder shows one extra feature row:
- **ID:** the branch name
- **Phase:** `not specified yet`
- **Artifacts:** none.

The ID is also added to the checkout's feature list used by Feature 004's placement (`agents.place`), so an agent labelled `005-export-csv` is placed there and not shown as "label names no feature". When `specs/<name>` appears, the reserved row is replaced by the normal Feature 001 row (spec FR-004).

## Agent configuration

```lua
vim.g.specforge = {
  agent = { kind = 'codex', args = {} },             -- optional; no default
  project_agents = { ['/abs/main/checkout'] = { kind = 'claude', args = { '--model', 'x' } } },
  worktree_dir = '/abs/folder',                       -- optional; default R6
}
```

**Validation:**
- `kind` is a non-empty string matching `^[A-Za-z0-9_.-]{1,64}$`.
- `args` is a list of strings, at most 32 of them, each at most 256 characters.
- An invalid configuration is reported once, and no agent is offered.

## Action record

One JSON line in `stdpath('state')/specforge/actions.jsonl`:

```json
{"time":"2026-12-01T10:02:11Z","session":{"herdr_socket":"/Users/me/.config/herdr/herdr.sock","nvim_pid":4242},
 "action":"start","authorized_by":"developer: confirmed dialog","project":"/Users/me/p","feature":"005-export-csv",
 "steps":[{"step":"worktree","ok":true},{"step":"register","ok":true},{"step":"label","ok":false,"error":"…"}],
 "result":"partial"}
```

- `action`: one of `start`, `open`, `start_agent` or `close`.
- `session`: the Herdr socket path and Neovim's process ID. Together they identify the session (constitution IV).
- `authorized_by`: who or what authorized the action (constitution IV). It is `developer: confirmed dialog` for start, open and start agent, `developer: typed name` for close, `developer: focus only` for an open that only focuses, and `none` for `cancelled` and `refused` records.
- `result`: one of `ok`, `partial`, `refused`, `failed` or `cancelled`. Cancelled actions are logged with no steps.

# Dashboard contract (slice 017)

This extends the [005 dashboard contract](../../005-feature-workspaces/contracts/dashboard.md). Keys, rows and messages not named here are unchanged. [Research](../research.md) R3, R4, R6, R7.

## Rows

| Row | Text | Style | Keys |
| --- | --- | --- | --- |
| Unregistered worktree (new, under its project, after the registered worktree rows) | `  <folder name>  (not registered) · 1 feature` / `· 2 features` | `SpecForgeUnregistered` → `SpecForgeDim` | `a`, `D`; `w`/`A`/`X`/`<CR>` explain (below) |
| Main checkout without features, worktrees with own features | `    No features here; N in worktrees below.` | unchanged | unchanged |
| Main checkout without features, no worktree features | `    No features: no feature folders under specs/.` (as today) | unchanged | unchanged |

## Keys

| Key | Row | Behaviour |
| --- | --- | --- |
| `a` | unregistered worktree | Confirm `Register <path>?` → `Register` / `Cancel`. Then the `register` action for that path. |
| `a` | any other row | Unchanged: prompts for a path to register. |
| `D` (new) | project row, or an unregistered worktree row | If the project has no unregistered worktrees: `No unregistered worktrees under <project>.` Otherwise confirm `Register N worktrees of <project>?` listing each path → `Register all` / `Cancel`, then one `register` action for all of them. |
| `D` | any other row | `Put the cursor on a project or an unregistered worktree to register its worktrees.` |
| `w`, `A`, `X`, `<CR>` | unregistered worktree | Nothing is done: `<name> is not registered: press a to register it, or D for all of this project's worktrees.` |
| `A` | feature without a workspace | Agent configured and Herdr live: confirmation `Open <fid> and start agent <kind>?` with the open plan lines and `  Agent     <kind> in the first pane (nothing typed)`; items `Open and start agent` (or `Keep tag` / `Replace tag`), `Change base…` (new branch only), `Cancel`. Then one `start_agent` action (open steps + agent). |
| `A` | feature with a workspace | Confirmation as today. In the action: reuse the first pane if it is an idle, empty shell, else add a tab (research R5). |

Refusals that stay: no agent configured, Herdr absent (`gate`), another action running, an inbox answer being sent, a feature in the main checkout without a workspace.

## Messages after an action

| Outcome | Message |
| --- | --- |
| Register, all ok | `Registered <path>.` / `Registered N worktrees of <project>.` |
| Register, some failed | `Registered N of M worktrees; FAILED <path>: <reason>.` |
| Register, declined | `Registration cancelled; nothing was changed.` |
| `A`, no workspace, ok | `Opened <fid> and started agent <kind> in its first pane.` |
| `A`, workspace, first pane reused | `Started agent <kind> in the first pane of <fid>.` |
| `A`, workspace, tab added | `Started agent <kind> for <fid> in a new tab (first pane not empty: <reason>).` |
| `A`, workspace opened, agent failed | `<fid>: done workspace, …; FAILED agent: <reason>. Press A again to start the agent (in the first pane if it is idle, otherwise in a new tab).` |

All path and name text is sanitized as today (`agents.sanitize`, `home_short`).

## Action log

See [data model](../data-model.md), "Action log additions". Every confirmation, decline, step and failure above writes exactly one `actions.jsonl` record.

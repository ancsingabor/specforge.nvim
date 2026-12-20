# Herdr integration contract (slice 017)

This extends the [005 contract](../../005-feature-workspaces/contracts/herdr.md) and the 006 read methods. Everything still goes through `lua/specforge/herdr.lua`. Checked against the schema of Herdr **0.9.5**, protocol **22** (`herdr api schema --json`); Q-live-017 re-checks it live ([quickstart](../quickstart.md)).

## Read methods

| Method | Params | Result fields used | Used by | Allow-list |
| --- | --- | --- | --- | --- |
| `session.snapshot` | — | `tabs[].{tab_id, workspace_id, number, pane_count}`, `panes[].{pane_id, tab_id, agent, display_agent}` | First pane decision, checks 1–2 | existing |
| `pane.process_info` | `{pane_id}` | `shell_pid`, `foreground_process_group_id` | First pane decision, check 3 | **added** to the read list |
| `pane.read` | `{pane_id, source="visible", format="text", strip_ansi=true}` | `text` | First pane decision, check 4 | existing (006) |

Read methods are only called inside a confirmed `start_agent` action and never send input.

## Action methods: result fields newly used

| Method | Result field | Use |
| --- | --- | --- |
| `worktree.open` | `root_pane.pane_id`, `already_open` | The pane `A` starts the agent in when the feature had no workspace. If `already_open` is true, the first pane decision runs instead. |
| `worktree.create` | `root_pane.pane_id` (already used by `start`) | Same, when `A` also creates the worktree. |

No new action method. `agent.start`, `tab.create`, `workspace.report_metadata`, `workspace.focus` are used as in 005.

## Errors

| Case | Response |
| --- | --- |
| `pane.process_info` or `pane.read` fails or times out | That check is `unknown`: a tab is added. Not retried. |
| `worktree.open` result has no `root_pane` | The `agent` step fails with `incompatible Herdr interface: worktree_opened without root_pane`; the workspace stays (FR-016a). |
| `agent.start` → `agent_pane_busy` in a reused pane | Retried as 005 does, for at most 15 s; then the step fails. The pane was idle at the check, so this only happens while the shell is still loading. |

## Still not used

`pane.send_text`, `pane.send_keys` and `pane.input.set` are never used to clear or prepare a prompt (research R5).

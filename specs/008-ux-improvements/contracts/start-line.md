# Contract: Start line (F3)

Extends the 005 start sequence (`workspaces.start`) and the 006/007 [Herdr contract](../../007-waiting-agents/contracts/herdr.md). There are no new Herdr methods.

## When

Only `n` → "Start with agent" (`workspaces.start` with `opts.agent`). Never `A` (`start_agent`), `w` (open) or a start without an agent (clarification Q5).

## Steps

`worktree → register → label → feature.json → agent → focus → start_line`

| # | Action | Herdr method | On failure |
| --- | --- | --- | --- |
| 1 | Resolve the template: `opts.agent.start_line` if set (`''` = off), else the preset's `M.start_line`; replace `{name}` | none | skipped: "no start line for this agent" |
| 2 | Wait until the pane reports `idle` or `done` with `launch_pending` false; `working`, `starting` and `unknown` keep polling; poll every 500 ms, up to 30 s | `snapshot` (via `herdr.fresh_snapshot`) | skipped at once on `blocked`, `ended` or a missing pane: "the agent was not ready (<state>)"; on a snapshot error: "Herdr went away (<error>)"; after 30 s: "the agent was not ready within 30 s" |
| 3 | If the preset has `start_ready`: read the screen once and ask it | `pane.read {pane_id, source = "visible"}` | skipped: "the agent is showing a prompt or its input is not empty" |
| 4 | Type the line, with no submit | `pane.send_input {pane_id, text = line}` (no `keys`) | skipped: "<error text>" |

The step never fails the start, and it is never retried (constitution III). It runs under the start's action token, so no inbox answer can interleave (006 Review 1 B1).

## Outcome and dashboard

See [data model](../data-model.md#start-line-outcome-on-the-starts-result). If any earlier step failed but the workspace is usable, the result is `copied`, as today.

## Preset functions

- `M.start_line`: a string, optional.
- `M.start_ready(screen) -> boolean`: pure, optional. It never reads agent text as instructions. It only recognizes the preset's own UI.

# Herdr integration contract (slice 005)

This extends the [004 contract](../../004-herdr-agent-observer/contracts/herdr.md). Transport, timeouts, validation and the read-only methods are unchanged. Everything still goes through `lua/specforge/herdr.lua`. Verified against Herdr **0.9.5**, protocol **22** ([research](../research.md) R1–R3, R8).

## Methods added to the allow-list

The allow-list is split. **Read** methods (004) may be called at any time. **Action** methods may only be called from an action the developer started and confirmed. `herdr.act(method, params, token, cb)` refuses an action method unless the caller passes the current action's token (from `begin_action`), so no code path calls one by accident (SC-004). The token is cooperative: it guards against mistakes, not against code that deliberately asks for one (Review 1 N1).

| Method | Params sent | Result fields used | Used by |
| --- | --- | --- | --- |
| `worktree.create` | `{cwd=<main checkout>, branch=<name>, base=<base>, path=<abs folder>, label=<name>, focus=false}` | `type=="worktree_created"`, `workspace.workspace_id`, `root_pane.pane_id`, `worktree.path` | Start, Open (branch without worktree) |
| `worktree.open` | `{cwd=<main checkout>, path=<worktree>, label=<name>, focus=false}` | `type=="worktree_opened"`, `workspace.workspace_id` | Open (worktree without workspace), repeat after a partial failure |
| `workspace.report_metadata` | `{workspace_id, source="specforge", tokens={specforge_feature=<name>}}`; `<name>` is `null` to remove the label | `type=="ok"` | Label; Close on a feature with no linked worktree (removes only the label) |
| `workspace.focus` | `{workspace_id}` | any `result` | Last step of Start and Open |
| `tab.create` | `{workspace_id, cwd=<worktree>, focus=true}` | `tab.tab_id`, root pane ID | Start agent later |
| `agent.start` | `{name="<kind>-<number>", kind, args, pane_id, timeout_ms=10000}` | `type=="agent_started"`, `agent.pane_id` | Start agent |
| `worktree.remove` | `{workspace_id}`; `force` is never sent | `type=="worktree_removed"` | Close (linked worktree) |

Feature 017 also uses `root_pane.pane_id` and `already_open` of `worktree.open` (see `specs/017-start-work-on-any-feature/contracts/herdr.md`).

`trust_repository` is not sent; 0.9.5 accepts the calls without it.

## Errors and SpecForge's response

| Error code | Meaning | Response |
| --- | --- | --- |
| `worktree_create_failed` | Git refused, for example the folder exists | Step fails. Show the first line of Git's message, then re-read the status. |
| `linked_worktree_source` | `cwd` was a linked worktree | A bug: SpecForge always sends the main checkout. Report and stop. |
| `worktree_not_found` | Nothing to open | Re-read the status, and offer Open again (which then uses `worktree.create`) |
| `dirty_worktree_requires_force` | Herdr's own dirty check | Refuse the close and list the changes (as for SpecForge's own check) |
| `not_linked_worktree` | Main checkout, or a worktree Herdr did not open | Refuse: "Open this feature in a workspace once, then close it" |
| `unsupported_agent_kind` | `kind` is not a Herdr agent manifest | Step fails: "Herdr has no agent kind '<kind>'; see `herdr` agent manifests". The worktree and workspace are kept. |
| `agent_pane_busy` | The pane is not at a shell prompt yet, for example a new workspace whose shell is still loading its configuration. Nothing was started. | Wait 0.3 s and send `agent.start` again, for at most 15 s. Then the step fails: "the new pane did not reach a shell prompt". This is the only retried error, because it is a definite refusal (found in dogfooding). |
| Any error from `worktree.create` | The worktree may still have been made (for example, the reply was lost) | Re-read Git. If the worktree exists at the confirmed folder, register it, so the feature has a row and `w` can finish it (Review 1 B1). |
| Timeout or connection loss during an action | Unknown outcome | Re-read Git and the snapshot before reporting. Never retry automatically (constitution III). |

## Known side effect

If no workspace is open for the main checkout, `worktree.create` and `worktree.open` open one ("repo parent", labelled with the repository name). Herdr does this on its own. The spec allows it in FR-010, and SpecForge never closes it.

## Still not used

`workspace.close` (removed after Review 1: SpecForge never closes a workspace that is not a linked worktree's), `pane.send_*`, `agent.prompt`, `agent.send_keys`, `agent.wait`, `agent.read`, `pane.close`, `workspace.create`, `workspace.rename`, `pane.report_metadata` (pane labels stay manual), `plugin.*`. The inbox slice adds what it needs.

## Re-verification

`tests/herdr_live.sh` adds Q-live-005 ([quickstart](../quickstart.md)). On an isolated headless server and a scratch repository, it runs each method above and the dirty and main-checkout refusals of `worktree.remove`.

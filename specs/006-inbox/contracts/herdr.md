# Herdr integration contract (slice 006)

This extends the [004](../../004-herdr-agent-observer/contracts/herdr.md) and [005](../../005-feature-workspaces/contracts/herdr.md) contracts. Transport, timeouts, validation and the existing methods are unchanged. Everything still goes through `lua/specforge/herdr.lua`. Verified against Herdr **0.9.5**, protocol **22** ([research](../research.md) R1–R3).

## Methods added

| Method | Kind | Params sent | Result fields used | Used by |
| --- | --- | --- | --- | --- |
| `pane.read` | read (`ALLOWED`) | `{pane_id, source = "visible" \| "recent", lines?, format = "text", strip_ansi = true}` | `result.type == "pane_read"`, `result.read.text` (string), `result.read.truncated` (boolean) | Parsing the question, the context and the re-check before a send |
| `pane.send_input` | action (`ACTIONS`, needs the live action token) | `{pane_id, text?, keys?}`, one call per delivery step | `result.type == "ok"` | Sending an answer |

`pane.send_input` is called only from the inbox's send action, which calls `begin_action('inbox.answer')` after the developer confirms, and `end_action` when the send finishes. The 005 token rule therefore applies: no other code path can type into a pane (SC-004). Only one action runs at a time (Review 1 B1): `begin_action` returns nil while another action holds the token (taken as lost after 2 minutes), so an inbox answer is refused while a 005 feature action runs, and a 005 action is refused while an answer is being sent.

## Snapshot fields now read

The snapshot validation in 004 is extended with these optional fields. A wrong type makes the snapshot `incompatible`, as in 004.

| Field | Type | Use |
| --- | --- | --- |
| `panes[].terminal_id` | string | Episode identity |
| `panes[].agent_session` | object with `value` (string) or null | Episode identity |
| `agents[].state_change_seq` | integer | Episode identity, and the delivery watch |
| `agents[].agent_status` | string | Unchanged (004) |

## Errors and SpecForge's response

| Error | Response |
| --- | --- |
| `pane.read` error or timeout | Item shows "question could not be read" and offers "open the pane". Before a send, it refuses with `herdr_unavailable`. |
| `pane_not_found` from `pane.send_input` | `send_failed`. Notice "the agent's pane is gone". Re-read the snapshot. |
| `invalid_key` | `send_failed`. Notice "the adapter asked for a key Herdr does not know". This is an adapter bug, and it is reported. |
| Transport error or timeout during a send | `send_failed` with `error = "transport"`. The outcome is unknown, so it is never retried automatically (constitution III). |
| `agent_blocked` | Never seen, because `agent.prompt` is not used (R1). |

## Still not used

`agent.prompt`, `agent.send_keys`, `agent.read`, `agent.wait`, `pane.send_text`, `pane.send_keys`, `pane.run`, `pane.wait_output`, `events.wait`, `notification.*`, `plugin.*`.

## Re-verification

`tests/herdr_live.sh` adds Q-live-006 ([quickstart](../quickstart.md)). On an isolated headless server, a fake agent (`tests/fixtures/fake_agent.sh`) reports `blocked` and reads one line. Q-live-006 checks:
- the shapes of `pane.read` and `pane.send_input`;
- that `state_change_seq` goes up;
- `agent_blocked`, `invalid_key` and `pane_not_found`;
- that the answer arrives and the agent leaves `blocked`.

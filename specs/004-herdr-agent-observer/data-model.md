# Data Model: Herdr Agent Observer

Everything here lives in memory while the observer is open. Nothing is saved to disk: when the observer reopens, it reads Herdr again (see [research](research.md) R1). Feature 001's registry and observations are unchanged.

## Herdr connection (`herdr.lua` state, one per open observer)

| Field | Meaning |
| --- | --- |
| `socket` | Resolved socket path (R9). |
| `status` | `connecting`, `live`, `uncertain`, `unavailable` or `incompatible`. |
| `reason` | Plain-word reason shown when `status` is not `live`, for example "Herdr is not running (no socket at …)", "Herdr 0.9.3 found; SpecForge needs 0.9.5 or later", "incompatible Herdr interface: snapshot.panes[2].pane_id missing" or "events lost; re-reading". |
| `version`, `protocol` | From `ping`. |
| `pane_ids` | Panes covered by the current subscription. |
| `retry` | Index into the reconnect delays: 0.5, 1, 2, 5 and 10 s. |
| `confirmed_at` | Time of the last successful snapshot read. |

```text
            open observer
                 │
                 ▼
            connecting ──ping fails──────────► unavailable ─┐
                 │ ping ok, version < 0.9.5 ──► incompatible │ (retry with
                 │ subscribe + snapshot ok                   │  back-off;
                 ▼                                           │  version and
   ┌──────────► live ◄──── snapshot ok ───┐                  │  shape errors
   │             │                         │                 │  are not
   │             │ events_lost / error /   │                 │  retried)
   │             │ EOF / connect failure   │                 │
   │             ▼                         │                 │
   │         uncertain ── reconnect, resubscribe, snapshot ──┘
   │
   └── any event: re-read the snapshot after 100 ms (state stays live)

  close observer → close every connection, drop all state
```

- **`unavailable`** is retried with back-off, so Herdr starting after SpecForge is picked up.
- **`incompatible`** is not retried until the observer is reopened.
- **`uncertain`:** every agent from the last confirmed snapshot stays visible, marked `uncertain` with the reason (FR-005).

## Agent view (one per Herdr agent shown or counted)

| Field | Source | Notes |
| --- | --- | --- |
| `pane_id` | snapshot `panes[].pane_id` | Key. Stable for the life of the pane. |
| `workspace_id` | snapshot | Used to find the workspace label. |
| `name` | `display_agent`, else `agent`, else `"agent"` | Sanitized (R10). |
| `state` | `agent_status` | `working`, `blocked`, `idle`, `done` or `unknown`, plus SpecForge's own `ended` (R5). |
| `status_text` | `state_labels[state]` | Optional, sanitized, shown as "(agent-reported)". |
| `place` | `foreground_cwd`, else `cwd`, canonicalized | Never shown when it is outside registered checkouts. |
| `confidence` | connection status | `confirmed` while `live`. `uncertain` otherwise. |
| `placement` | see below | |

An agent is a pane that appears in `agents[]` of the snapshot, or whose `agent` field is set. Panes without an agent (plain shells) are ignored. So is the pane whose ID equals `$HERDR_PANE_ID` (FR-012).

**Ended:** the observer keeps an in-memory set of the pane IDs it has seen as agents since it opened.

- If one of those panes is still in the snapshot but is no longer an agent, its view stays with `state = ended`, together with its last placement.
- If the pane is gone from the snapshot, the view is dropped.

## Placement (result of FR-002 for one agent)

| Field | Values |
| --- | --- |
| `checkout` | Canonical path of the registered checkout whose path is the longest one containing `place` (R8), or `nil`. |
| `feature` | A feature ID from that checkout's Feature 001 observation, or `nil`. |
| `source` | `label`, `branch` or `current`. Shown in brackets. |
| `reason` | When `feature` is nil: `no label, branch "<b>" names no feature, no current feature`, `label "<v>" names no feature`, `checkout not yet observed`, and so on. |

**Rule** (applied in order; the first that matches wins):

1. If the pane token `specforge_feature`, else the workspace token, is present:
   - It must equal a feature ID of the checkout, or be the 3-digit prefix of exactly one feature ID. Then `source = label`.
   - Otherwise the agent is shown as **feature unknown** with the reason `label names no feature`. The rule stops here and does not fall through to the next steps.
2. If the branch (R7) starts with `NNN-` or equals `NNN`, and exactly one feature of the checkout has the prefix `NNN`: `source = branch`.
3. If `.specify/feature.json` → `feature_directory` is `specs/<id>` and `<id>` is a feature of the checkout: `source = current`.
4. Otherwise the agent is shown as **feature unknown** with the reason.

- **No checkout:** the agent only adds to the per-session count "N agents outside registered projects". Nothing else about it is kept.
- **Inputs:** the feature IDs come from the latest Feature 001 observation of that checkout. Mapping never reads `specs/` again.
- **Not yet observed:** if the checkout has no observation yet, the reason is `checkout not yet observed`.

## Validation of Herdr responses

These fields are required. If any is missing or has the wrong type, the connection becomes `incompatible` (R9):

- **`ping`:** `result.type == "pong"`, `version` a string, `protocol` an integer.
- **`session.snapshot`:** `result.snapshot`. It has `version`, plus `panes[]`, `workspaces[]` and `agents[]` as arrays.
  - Each pane: `pane_id` and `workspace_id` are strings, `agent_status` is a string.
  - Optional pane fields that must have the right type when present: `cwd`, `foreground_cwd`, `agent`, `display_agent`, `tokens`, `state_labels`.
  - Each workspace: `workspace_id`, plus `tokens` when present.
- **Subscription:** the first line is `result.type == "subscription_started"`. After that each line is either `{event, data}` or `{error:{code,message}}`.
- **Unknown states:** an `agent_status` outside the five known values is shown as `unknown`. This is not treated as incompatible.

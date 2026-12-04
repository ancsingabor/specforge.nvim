# Data Model: Human Inbox

Everything here is in memory, except the audit trail. Herdr remains the only source of agent state (constitution III).

## Blocked episode

One period in which one agent is blocked. Derived from the snapshot ([research](research.md) R3).

| Field | Source | Notes |
| --- | --- | --- |
| `pane_id` | snapshot pane | Where answers go |
| `terminal_id` | snapshot pane | Changes when the pane's terminal is replaced |
| `kind` | snapshot pane `agent` | Selects the adapter (R4). Sanitized. |
| `session` | `agent_session.value` or `nil` | Changes when another agent session starts in the same terminal |
| `seq` | snapshot agent `state_change_seq` | Changes on every state change |
| `first_seen` | SpecForge clock (`vim.uv.now`) | In memory only. Waiting time = now − `first_seen`. |

**Key:** `pane_id|terminal_id|kind|session|seq`. Two snapshots belong to the same episode only if every field is equal.

## Inbox item

| Field | Notes |
| --- | --- |
| `episode` | As above |
| `project`, `feature` | From Feature 004 placement. `feature` may be "feature unknown". `project` is nil for an agent outside every registered project. |
| `agent_name` | Sanitized display name (004) |
| `adapter` | The name of the adapter used, or `generic` |
| `parse` | The adapter's result (below), or nil while the first read is pending |
| `fingerprint` | SHA-256 of the parsed question and choice labels, with whitespace collapsed |
| `skipped` | Set by `s`. Cleared when the episode or the fingerprint changes. The fingerprint is recomputed from a fresh screen read on every tick of a 1-second timer, which runs while the dashboard is open and items exist. |
| `pending` | `nil`, `sending` or `watching`, with an `entry_id` (R8) |
| `notice` | Last message for the developer, for example "the question changed — not sent" or "the answer may not have been taken" |

**Life cycle:**

```text
snapshot shows blocked ──► listed (parse pending) ──► parsed (understood | not understood)
        ▲                                   │
        │                        developer confirms an answer
        │                                   ▼
        │                     fresh checks ──fail──► refused (notice, item refreshed or removed)
        │                                   │ pass
        │                          authorized record ──write fails──► not sent (notice)
        │                                   ▼
        │                         send_input ──error──► send_failed (notice)
        │                                   ▼
        │                     watching (confirm_ms) ──► confirmed: item disappears when no longer blocked
        │                                   └────────► not_confirmed: notice + "open the pane"
        └──────── new seq / new question ◄── agent re-blocks
```

**Ordering:** not-skipped items first, then skipped ones. Within each group, the oldest `first_seen` comes first, then the pane ID.

## Adapter parse

The result of `adapter.read(screen)` ([contract](contracts/adapter.md)).

| Field | Notes |
| --- | --- |
| `understood` | `false` means the generic behaviour: "open the pane" and "skip" only |
| `question` | One or more lines of text, sanitized by the core before display |
| `choices` | A list of `{label, id}`, at most 9, numbered 1–9 in the inbox |
| `free_text` | `false`, or `{multiline = false}` |

## Answer

| Field | Notes |
| --- | --- |
| `kind` | `choice` or `text` |
| `value` | The choice label, or the typed text (single line, R6) |
| `steps` | The adapter's delivery steps, validated by the core (R6): at most 4 `{text?, keys?}` |

## Audit entry

Stored in `stdpath('state')/specforge/audit/<project key>.jsonl`, or `unregistered.jsonl`, append-only (R7). One JSON object per line. An **entry** is every record with the same `id`.

Common fields on every record: `v = 1`, `id` (random, 16 hex digits), `time` (ISO 8601 UTC), `type`.

| `type` | Extra fields | Written when |
| --- | --- | --- |
| `authorized` | `project` (path), `feature`, `agent = {name, kind, pane_id, terminal_id, session, seq}`, `question`, `choices`, `shortened`, `answer = {kind, value}`, `authorized_by = "developer"`, `via = "inbox"`, `adapter` | After the checks pass and before anything is sent. If it fails, nothing is sent. |
| `refused` | The same fields as `authorized`, plus `reason` (`not_blocked`, `replaced`, `ended`, `question_changed`, `herdr_unavailable`, `unsafe_input`, `adapter_error`) | The checks failed. Nothing was sent. |
| `sent` | `steps_sent` (a count) | `pane.send_input` succeeded for every step |
| `send_failed` | `steps_sent`, `error` (a Herdr error code) | A step failed. The later steps were not sent. |
| `confirmed` / `not_confirmed` | — | After the watch (R8) |

**Validation and limits:**
- `question` and `choices` together are at most 500 characters after sanitizing and masking. If cut, `shortened = true`.
- `answer.value` is masked (R9). The text of a choice is the adapter's label, not the pane's raw output.
- No other agent output is stored: no context, and no screen.
- The audit view reads every file and skips a line that is not valid JSON, counting it as "unreadable lines: N". It shows one row per entry, newest first: the time, project, feature, agent, question, answer, and the outcome (`confirmed`, `not confirmed`, `sent`, `send failed`, `refused: <reason>`, or `outcome unknown` when only `authorized` exists).

## Configuration

`vim.g.specforge.inbox`, optional:

| Key | Default | Notes |
| --- | --- | --- |
| `adapters` | `{ claude = 'claude' }` | Maps Herdr agent kind to a preset name (`claude`, `line`, `generic`), a Lua module name, or `false` |
| `confirm_ms` | `10000` | FR-006 |
| `context_lines` | `15` (40 before dogfooding F6) | FR-003 |

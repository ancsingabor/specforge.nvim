# Data Model: Waiting Agents & Continue Policy

Everything is in memory except the audit trail, as in 006. Herdr is the only source of agent state (constitution III). Spec Kit artifacts are the only source of artifact facts.

## Waiting episode

One period in which one agent is idle or done after a finished turn ([research](research.md) R2).

| Field | Source | Notes |
| --- | --- | --- |
| `pane_id`, `terminal_id`, `kind`, `session` | snapshot | As for a blocked episode (006) |
| `completion` | `agents[].completion_seq`, or the `state_change_seq` at which SpecForge first saw idle or done after another state | One value per finished turn |
| `state` | `idle` or `done` | A flip between them keeps the episode |
| `first_seen` | `vim.uv.now()` | Kept across the dashboard ↔ watcher handover (R5) |

**Key:** `pane_id|terminal_id|kind|session|c<completion>`. Blocked episodes keep 006's key, so the two can never collide.

## Inbox item (006, extended)

| Field | Notes |
| --- | --- |
| `type` | New: `blocked` (006) or `waiting` |
| `wparse` | Waiting items only: `{waiting = true, question}` from `read_waiting`. An item exists only when `waiting` is true. |
| `reads` | Waiting items only: how many screen reads were taken (at most 2, R3) |
| `fingerprint` | As in 006, from the question (a waiting item has no choices) |
| `decision` | Nil, `pending` (the labeller is running), or a policy decision (below) |
| Other fields | As in 006: `project`, `feature`, `agent_name`, `adapter`, `skipped`, `pending`, `notice` |

**Ordering:** unchanged. Items that are not skipped come first, oldest `first_seen` first, blocked and waiting items mixed.

**Life cycle of a waiting item:**

```text
snapshot: idle/done, new completion ─► read screen ─► waiting? ─no─► (one more read after 1 s) ─no─► no item
                                                         │ yes
                                                         ▼
                                                   listed (type waiting)
                                                         │
                    policy mode off ◄────────────────────┼──────────────► mode show/auto: label + facts + rule
                    (developer only)                     │                    │
                                                         │      show: decision record, marking ("would send" / "would ask")
                                                         │      auto + send: fresh checks ► authorized(policy) ► send ► watch
                                                         │      auto + ask: decision record, marking, notify
                                                         ▼
                              developer: t (reply) or y (accept) ► confirm ► fresh checks ► authorized(developer) ► send ► watch
                                                         │
             agent works / blocks / ends / is replaced / new completion ─► item removed (within 2 s)
```

## Waiting parse

The result of `adapter.read_waiting(screen)` ([adapter contract](contracts/adapter.md)).

| Field | Notes |
| --- | --- |
| `waiting` | `true` only when the adapter found a question |
| `question` | At most 6 lines, sanitized by the core before display, fingerprinting and storage |

## Continue policy settings

From `vim.g.specforge.policy` only ([research](research.md) R9).

| Field | Default | Validation |
| --- | --- | --- |
| `projects[<path>].mode` | `off` | `off`, `show` or `auto`. Anything else makes the policy act as off, with a notice. |
| `projects[<path>].reply` | none. Show mode uses `Yes, continue with the next task in tasks.md.` | A string of 1–500 characters, with no control character or newline. Auto mode requires one. |
| `projects[<path>].labeller` | `rules` | `rules`, `ai`, or a Lua module name |
| `label_timeout_ms` | `10000` | A positive integer |
| `max_consecutive` | `5` | A positive integer |
| `notify` | `true` | A boolean |

`vim.g.specforge.watch` (default `true`) turns off the background watcher (R5). The project path is matched after `~` is expanded and the path resolved.

## Label

| Field | Notes |
| --- | --- |
| `label` | `continuation`, `real_decision`, `unknown` (an invalid result) or `error` (raised, failed or timed out) |
| `reason` | At most 200 characters, sanitized and masked. Labelled as derived text when shown. |
| `labeller` | The labeller's name |

## Artifact facts

From `observer.feature_facts` ([research](research.md) R6), read when the decision is made and again before an automatic send.

| Field | Notes |
| --- | --- |
| `feature` | The feature ID, or nil when unknown |
| `workspace` | The path of the worktree or checkout the facts were read from |
| `phase` | Feature 001's phase label |
| `tasks_path` | Relative to `workspace` |
| `next_task` | `{id?, text}`, with `text` sanitized and at most 200 characters, or nil |

## Policy decision

| Field | Notes |
| --- | --- |
| `mode` | `show` or `auto` |
| `rule` | `continue-v1` |
| `outcome` | `send` (auto only), `proposed` (show, would send) or `asked` |
| `reason_code` | When asked: `label_decision`, `label_unknown`, `labeller_error`, `labeller_timeout`, `feature_unknown`, `not_implementing`, `no_next_task`, `task_already_replied`, `consecutive_limit`, `action_busy`, `settings_invalid` or `audit_unwritable` (shown on the item only, since it cannot be stored) |
| `label`, `reason`, `labeller` | From the label |
| `facts` | The artifact facts |
| `reply` | The fixed reply that would be or was sent |

**Rules ([research](research.md) R8):**
- At most one decision per waiting episode, also across restarts, which the audit trail ensures. An episode counts as decided when it has a `decision` record, or an `authorized` or `refused` record by the policy.
- `send` requires every condition in R8, and the rule is a pure function of `(settings, label, facts, history)`.
- The history is this agent's `authorized` records in the project's audit file, where the agent is `terminal_id` plus session. It holds the automatic replies since the last developer reply, and the task each automatic reply was sent for.

## Audit records (006, extended)

The file, append path, `v = 1`, masking and the 500-character cut are as in 006. New optional fields:

| Field | On | Notes |
| --- | --- | --- |
| `item` | every record of a waiting item | `"waiting"`. When absent, the item is blocked (006). |
| `agent.completion` | waiting records | The episode's completion marker |
| `policy` | `decision`, and `authorized` or `refused` by the policy | The policy decision table above, without `reply`, which is stored as `answer` |
| `proposal` | `authorized` by the developer | The `id` of the show-only `decision` entry they accepted |

**New record type:**

| `type` | Extra fields | Written when |
| --- | --- | --- |
| `decision` | Common item fields (`project`, `feature`, `agent`, `question`, `shortened`, `adapter`), `item`, `policy` | A show-only decision (`proposed` or `asked`), or an auto-mode decision that asks the developer. Nothing is sent. |

**Who authorized it:**
- `authorized_by = "developer"`: a reply typed with `t`, or a proposal accepted with `y`.
- `authorized_by = "policy"`: an automatic reply, with `via = "policy"`.

**Audit view outcomes added:** `proposed`, `asked: <reason>`, and the 006 outcomes for automatic replies prefixed `auto ·`. The `A` key filters automatic replies.

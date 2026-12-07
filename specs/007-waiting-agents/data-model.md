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

## Continue policy settings (first version; superseded by Judge settings below)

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

## Label (first version; superseded by Judge result below)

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

## Policy decision (first version; superseded by Judge decision below)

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

---

# Amendment after dogfooding (2026-12-05)

See [research](research.md) R13–R20. These entities replace the continue policy settings, the label and the policy decision above; the waiting episode, the inbox item, the waiting parse and the artifact facts stand, with the changes noted.

## Inbox item, changed fields

| Field | Notes |
| --- | --- |
| `wparse` | With the judge on: the judge's question when it is on the screen (`on_screen`), else the adapter's; `{waiting, question, source = 'judge'\|'adapter'}`. "Question not read" items have `question = ''`. |
| `screen_hint` | The adapter's reading of the judged screen, kept for the fallback when the judge fails |
| `decision` | Nil, `pending` (`judging…`), or a judge decision (below) |
| `learn` | `{question, reply}` after a developer reply was sent on an item the judge left to the developer, until the offer is answered |

## Judge settings

From `vim.g.specforge.judge` only ([research](research.md) R18).

| Field | Default | Validation |
| --- | --- | --- |
| `projects[<path>].mode` | `off` | `off`, `show` or `auto`; anything else acts as off, with a notice |
| `projects[<path>].judge` | `ai` | `ai`, `fixed` or a Lua module name |
| `timeout_ms` | `15000` | A positive integer |
| `max_consecutive` | `5` | A positive integer |
| `notify` | `true` | A boolean |

`vim.g.specforge.policy` without `judge`: one notice, and the judge acts as off (R18).

## Reply rule

The [rules contract](contracts/rules.md).

| Field | Notes |
| --- | --- |
| `id` | `S<n>` (shared) or `P<n>` (project), never reused |
| `kind` | One line, 1–200 characters; shown to the judge |
| `reply` | One line, 1–500 characters, no control character; never shown to the judge; the only text sent automatically |
| `plan` | Continues the plan: needs a known feature with a next unchecked task |
| `enabled` | Disabled rules are not given to the judge and never applied |
| `made`, `changed` | Time, and `starter` or `developer` |
| `list` | `shared`, or the project's main checkout |

**State transitions:** saved → (edited \| disabled ↔ enabled)* → deleted. Every transition writes one `rule` audit record.

## Judge result

| Field | Notes |
| --- | --- |
| `waiting` | Asking or not |
| `question` | Must be on the screen (`on_screen`), else `question_not_found` |
| `rule` | An ID from the input's rules, or nil |
| `reason`, `kind` | Derived text, at most 200 characters each, sanitized and masked |
| `judge` | The judge's name |
| `status` | `ok`, `invalid`, `error` or `timeout` |

## Judge decision

| Field | Notes |
| --- | --- |
| `mode` | `show` or `auto` |
| `outcome` | `reply` (auto, sent), `proposed` (show, would reply) or `asked` |
| `reason_code` | When asked: `judge_error`, `judge_timeout`, `judge_invalid`, `question_not_found`, `no_rule`, `rule_unknown`, `rule_disabled`, `plan_feature_unknown`, `plan_no_task`, `task_already_replied`, `consecutive_limit`, `developer_replied` (the developer already replied in this turn; Review 1 S1), `mode_changed`, `rule_changed`, `action_busy` or `audit_unwritable` |
| `rule` | `{list, id, kind, reply, plan}` as it was at the decision, or nil |
| `reason`, `kind`, `judge` | From the judge result |
| `facts` | The artifact facts |

**Rules ([research](research.md) R17):** at most one decision per waiting episode, also across restarts (the audit trail); after a restart the recorded decision is shown again (finding D2). `reply` requires every condition in R17, as a pure function of `(settings, result, rules, facts, history)`.

## Audit records, amended

| Field or type | Notes |
| --- | --- |
| `judge` | On `decision` records, and on `authorized` or `refused` by the judge: the judge decision table above. First-version records with `policy` stay readable. |
| `authorized_by = "judge"`, `via = "judge"` | An automatic reply. `"policy"` from the first version counts the same in the history. |
| `proposal` | On `authorized` by the developer: the `id` of the accepted `decision` |
| `type = "rule"` | `{action = save\|edit\|enable\|disable\|delete, list, before, after}`; in the project's audit file, or `audit/shared-rules.jsonl` for the shared list |

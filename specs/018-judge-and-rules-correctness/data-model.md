# Data Model: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · [Specification](spec.md) · [Research](research.md)

Only what changes. Everything else is as in 007 (data model: Judge settings, Judge result, Judge decision; rules contract) and 006 (audit records).

## Task facts (FR-001–FR-004, R1)

Returned by `observer.feature_facts(checkout, feature_id, cb)`, stored in the item's decision and in `decision` audit records.

| Field | Type | Meaning |
| --- | --- | --- |
| `feature` | string \| nil | The feature id; nil when the feature is unknown (unchanged) |
| `workspace`, `phase`, `tasks_path` | as today | Unchanged |
| `next_task` | `{id, text}` \| nil | The first unchecked task (unchanged) |
| `tasks` | table, **new** | `{state, done, total, reason?}` |
| `input_box` | `'empty'` \| `'text'` \| `'unknown'`, **new** | The adapter's reading of the input box on the judged screen (R8). Added by the policy, not the observer |
| `error` | string \| nil | Only for a folder that exists but cannot be read (unchanged meaning, narrower use) |

`tasks.state`:

| State | When | `done`, `total` | Facts text (`policy.tasks_text`) |
| --- | --- | --- | --- |
| `no_folder` | `specs/` or `specs/<id>/` has no entry at all (`lstat` finds nothing) | nil | `no feature folder yet` |
| `no_file` | the folder exists, `tasks.md` does not | nil | `no tasks.md yet` |
| `empty` | `tasks.md` has no task line | 0, 0 | `tasks.md has no tasks` |
| `progress` | at least one unchecked task | N, M | `N/M done · next <id> <text>` |
| `done` | every task line checked | M, M | `all M done (M/M)` |
| `unreadable` | `tasks.md` exists but is not a file, larger than 1 MiB, or cannot be read | nil | `tasks.md could not be read (<reason>)` |

A task line is `- [ ]`, `- [x]` or `- [X]` at the start of a line after spaces, with `-` or `*` (the pattern `next_task` uses).

Validation: `progress` implies `next_task ~= nil`; `done` and `empty` imply `next_task == nil`. A stored decision written before 018 has no `tasks`: its facts line is rendered as before.

## Judge input (R2, R8)

Added to `JudgeInput.facts` (judge contract): `tasks` (the text of the table above, one line), `input_box`. Never the rules' replies, as before.

## Judge decision (item and `decision` audit record)

| Field | Change |
| --- | --- |
| `facts` | Gains `tasks` and `input_box` |
| `rejudge` | **New, optional**: `{cause = 'rule_change', list = 'shared' \| <main path>, rule_record = <audit id> \| null}` on a decision made by a re-judge (R3) |
| `reason_code` | New codes `plan_no_tasks_file`, `plan_all_done` (R1) |

## Waiting item (inbox, in memory)

| Field | Type | Meaning |
| --- | --- | --- |
| `rejudge_hold` | completion marker \| nil | Set by `m` (R4). While it equals `completion`, rule changes do not re-judge the item |
| `rejudge_missed` | rejudge cause \| nil | The last rule change skipped while a save flow was open; replayed once if the flow is cancelled |
| `rejudge_due` | rejudge cause \| nil | A rule change arrived while the item's judge call was running; one re-judge with this cause follows |
| `placed` | `{project, main}` | The placement the current decision was made for; a change clears `decision`, `judge_mode`, `rejudge_hold` (R5, D3) |

State changes of one item's turn:

```text
listed, decided ──rule change (covered, not held)──▶ judging ──▶ decided (new record, rejudge set)
      │                                                 ▲
      │ m pressed → held ──save──▶ Send? ──Send──▶ sent by developer (watched; turn over)
      │                  │                 └Not now / refused──▶ held until the next turn
      │                  └cancel──▶ not held (one re-judge if a change was missed)
      └ placement lost ──▶ no decision; "judge: off (project unknown)" when the project is unknown
```

## Rule (rules files, R6, R7)

No format change. Notes:
- **Built-in**: the shared rule with `id = 'S1'` and `made.by = 'starter'`. Restore writes it with `made = {time, by = 'starter'}`, `enabled = true` and the original `kind`, `reply`, `plan = true`; `next` is unchanged.
- **Overlap** is computed, not stored.

## Audit records

| Record | Change |
| --- | --- |
| `rule` | New `action = 'restore'` (`before = null`, `after` = S1) |
| `authorized` (developer reply) | New optional `rule = {list, id}` when the reply is a "Send now" after saving that rule (FR-007). `authorized_by = 'developer'`, `via = 'inbox'`, as for any developer reply |
| `decision` | `judge.facts.tasks`, `judge.facts.input_box`, optional `judge.rejudge` |

`audit.history()`: `decided[completion]` keeps the **last** `decision` record of a turn; a judge send still sets `true` (R3).

## Rules change signal (R3)

| Field | Meaning |
| --- | --- |
| signature per file | `{size, mtime, hash}` of the last seen content |
| list key per file | `'shared'` or the file's `project` field, remembered for deleted files |
| listeners | `fn(list_key, info)`, `info = {rule_record = id \| nil, source = 'local' \| 'watch'}` |

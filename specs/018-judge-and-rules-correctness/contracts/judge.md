# Judge and adapter contract changes (slice 018)

Amends [007's judge contract](../../007-waiting-agents/contracts/judge.md) and [adapter contract](../../007-waiting-agents/contracts/adapter.md). Only the changes are listed. [Research](../research.md) R1, R2, R3, R8.

## Adapter: `input_box` (optional)

```lua
---@field input_box fun(screen: string[], ansi?: string[]): 'empty'|'text'|'unknown'  -- optional, pure
```

- *(Dogfooding D1.)* `ansi` is the same screen read with its colour codes (Herdr `pane.read` with `format = 'ansi'`), read by the core only for an adapter that has `input_box`. The `claude` preset drops dimmed text (SGR 2), because Claude Code shows a dimmed suggested prompt in an empty box. Without `ansi`, content in the box is `unknown`. The reading is also checked before every reply: `text` refuses with `input_not_empty`.

- Called by the core with `pcall` on the screen the judge reads. Missing, raising, or returning anything else → `unknown`.
- `empty`: the agent's input box is on the screen and holds no typed text (a dimmed placeholder is not text).
- `text`: the input box holds typed, unsent text.
- `unknown`: the adapter cannot tell (no box found, a menu in place of the box, an unknown screen).
- Agent-specific: the core never parses the box itself (FR-026). Presets: `claude` defines it; `generic` and `line` do not (always `unknown`).
- `claude.start_ready(screen)` (008) is `input_box(screen) == 'empty'` and no numbered menu, unchanged in behaviour.

## Judge input

```lua
---@field facts {feature: string|nil, phase: string|nil, next_task: string|nil,
---             tasks: string, input_box: 'empty'|'text'|'unknown'}
```

`tasks` is the one-line text of the task state ([data model](../data-model.md#task-facts-fr-001fr-004-r1)).

## `ai` prompt

The facts block becomes:

```text
feature: 018-judge-and-rules-correctness        (or: unknown)
phase: Task list present
tasks: 3/8 done                                  (or: no feature folder yet | no tasks.md yet | tasks.md has no tasks | all 8 done (8/8) | tasks.md could not be read (…))
next task: T004 Add the counter                  (or: none)
input box: empty (read by the agent's adapter)   (or: has text … | unknown)
```

Instruction changes:
- When `waiting` is true, always give in `kind` a one-line general description of this sort of question (at most 200 characters), never the question itself (FR-021). `kind` stays null when `waiting` is false.
- "The facts give the input box as read by the agent's adapter. When it says empty or has text, trust it over your own reading of the screen: text above the input box has already been sent. When it says unknown, read the screen yourself." (FR-024)

Schema `judge`: unchanged.

## `fixed`

`kind` is always `nil` (it was the question's first line; FR-020).

## Kind-only call (`m`, R2)

`policy.suggest_kind(it, cb)`: runs the `ai` judge once with the item's screen (one fresh read), facts, `input_box` and `rules = {}`. `cb(kind | nil)`. Only `kind` of an `ok` result with `waiting = true` is used. No decision, no `decision` record, nothing sent; the 013 usage record is written as for any judge call. Runs only when "an AI judge is configured" ([research](../research.md) R2); otherwise `cb(nil)` at once. Time limit: the judge's `timeout_ms`.

## Re-judge (R3)

`policy.judge_turn(it, lines, adapter_parse, cb, opts)`: with `opts.rejudge = {cause, list, rule_record}`, the "already decided in this turn" check is skipped, and the decision record gets `judge.rejudge`. Everything after it (`decide`, `auto_send`, the send path's fresh checks) is unchanged.

## Facts line (details)

```text
  facts: phase Task list present · tasks 3/8 done · next task T004 Add the counter · input box empty
  facts: no feature folder yet · input box unknown
  facts: phase Plan present · no tasks.md yet · input box empty
  facts: phase Task list present · all 8 done (8/8) · input box text
```

## Reason texts

| Code | Text |
| --- | --- |
| `plan_no_tasks_file` | there is no tasks.md yet |
| `plan_all_done` | every task in tasks.md is done |
| `plan_no_task` | tasks.md has no unchecked task (unchanged; used for `empty` and `unreadable`) |

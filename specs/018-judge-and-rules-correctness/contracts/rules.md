# Rules and inbox contract changes (slice 018)

Amends [007's rules contract](../../007-waiting-agents/contracts/rules.md) and [dashboard contract](../../007-waiting-agents/contracts/dashboard.md). Only the changes are listed. [Research](../research.md) R2–R7.

## Module `specforge.rules`

| Function | Returns |
| --- | --- |
| `restore_starter()` | `true` when S1 was re-added; `nil, 'present'` when S1 exists; `nil, err` otherwise. Writes a `rule` record (`action = 'restore'`) first |
| `is_builtin(rule)` | `rule.list == 'shared' and rule.id == 'S1' and made.by == 'starter'` |
| `overlaps(kind, reply, list_key, except_id?)` | The enabled rules that overlap (pure; R7) |
| `on_change(fn)` | Registers `fn(list_key, info)` for every rules change (R3) |
| `watch()` / `unwatch()` | The rules folder watch, started and stopped with the inbox watcher |

`save`, `update`, `delete` and `restore_starter` call the listeners after a successful write, with `info.rule_record` = the id of their `rule` audit record.

## Save flow (`learn`)

1. `Kind of question:` prefilled with the suggested kind. With none: the kind-only call first (`Kind: suggesting…`), then the field, prefilled with its answer or empty. An empty field's prompt is `Kind of question (e.g. asks whether to continue with the next task): `. Never the question text.
2. `Reply:` as before.
3. `Continues the plan (needs a next task)?` as before.
4. `Save to:` as before; with the project unknown: `Save to (project unknown: only the shared list, used in every project):` with `All projects` only.
5. The risky-step question, as before.
6. **New:** when `overlaps(…)` is not empty, the comparison is echoed:
   ```text
   New rule (shared): asks whether to continue with the next task → "yes go on"
   Overlaps S1 (shared, built-in): asks only whether to continue with the planned work (the next task, the tests); never a destructive or out-of-plan step → "Yes, continue with the next task in tasks.md."
   ```
   then `This rule overlaps S1. Save anyway?` `Save anyway` / `Cancel`.

Rules view edits of `kind` or `reply` run step 6 against the other rules.

## "Send now" (inbox, `m` only)

After a rule is saved from `m` and the item is still listed, waiting and not watched:

```text
Send 'Yes, continue with the next task in tasks.md.' to claude-1 now?   [Not now] [Send]
```

- `Send`: the developer-reply path (`send_reply`, `by = 'developer'`, `via = 'inbox'`, action `inbox.reply`), with `rule = {list, id}` on the `authorized` record. Messages as for a reply: `Sent. Waiting for <agent>…` or the refusal reason.
- `Not now` or Escape: nothing sent; the item stays held for this turn.
- The learning offer after `t` is unchanged: no Send step (its item has already been answered).

## Re-judge after a change (inbox, policy)

`policy.rules_changed(list_key, info)`, called by the listeners in the Neovim that runs the inbox watcher. For each covered item that qualifies ([research](../research.md) R3): `inbox.rejudge(it, cause)`. Items held by `m`, watched, mid-send, not waiting, of another project, or whose judge lock is held by another Neovim are skipped. Notify (when `notify` is on): `Rules changed: judging N waiting item(s) again.`

## Inbox details

```text
judge: off (project unknown)
```

for a waiting item with no project, when the judge is on for at least one project. An item that loses its placement loses its judge mark (`→ would ask` etc.) at the same snapshot.

## Rules view

```text
SpecForge rules — shared and per project (S = all projects, P = this project)
[j/k] move  [e] kind  [r] reply  [c] continues plan  [t] on/off  [D] delete  [S] restore starter  [q] close

Shared
  S1 (built-in) ✓ plan  asks only whether to continue with the planned work … → "Yes, continue with the next task in tasks.md."
```

- `D` on S1: `S1 is the built-in starter rule. Disable it instead?` `Disable instead` / `Delete` / `Cancel`.
- `S`: restore. Present: `S1 is already present.` Restored: `S1 restored.`
- Styling of `(built-in)` is slice D.

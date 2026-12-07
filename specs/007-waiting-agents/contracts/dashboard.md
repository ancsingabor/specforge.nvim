# Dashboard, inbox view and audit view contract (slice 007)

These are changes to the [006 contract](../../006-inbox/contracts/dashboard.md) ([research](../research.md) R11). Untrusted text is always sanitized before display.

## Dashboard inbox section

The section now counts blocked and waiting items together:

```text
Inbox (3)
  ! claude · 006-inbox · 4m · Do you want to proceed with git push origin…
  ? claude-2 · 007-waiting-agents · 1m · Should I start with the tests? → would send
  ? codex-1 · feature unknown · 20s · Which storage should I use, SQLite or files?
```

- `!` marks a blocked item and `?` a waiting one. A skipped item shows `~`.
- In show-only mode, a waiting item adds `→ would send` or `→ would ask`. In auto mode an asked item adds `→ asked you`.
- When the policy has replied within the last 10 minutes, a line `Policy replied to <agent> (<feature>) <age> ago` appears under the section, at most 3 such lines.

## Inbox view: a waiting item

```text
> ? claude-2 · specforge / 007-waiting-agents · 1m
────────────────────────────────────────────
Waiting for a reply (reported by the agent, adapter: claude)
  I finished the implementation. Should I start with the tests?
Policy (show only): would send "Yes, continue with the next task in tasks.md."
  label: continuation · reason (from rules, derived): asks to continue; no choice or destructive word
  facts: phase Task list present · next task T014 Add the audit filter
Keys: t reply · y accept proposal · s skip · f open pane
Recent output (not stored)
  …15 lines, sanitized…
```

| Key | On a waiting item |
| --- | --- |
| `t` | One-line reply (`vim.ui.input`), then the 006 confirmation. A multi-line reply is refused: "this agent takes one line". |
| `y` | Only when the item shows "would send": fills in the fixed reply, then the confirmation |
| `1`–`9` | Shows "this agent is waiting for a reply; press t" |
| `s`, `f`, `L`, `q`, `j`, `k` | As in 006 |

**Confirmation:** `Send to <agent> (<feature>): <reply>?`, as in 006.

**Policy lines:**
- **Mode off:** no policy line.
- **Labeller pending:** `Policy: labelling…`.
- **Asked:** `Policy (<mode>): asks you — <reason text>`, for example "tasks.md has no unchecked task" or "labeller timed out".

**Notices added:**
- `Not sent: <agent> worked since you opened this.`
- `Not sent: another action is running.`
- `Policy replied to <agent>: <reply>` (also `vim.notify` when `notify = true`)
- `Policy asks you about <agent>: <reason>` (auto mode, `vim.notify` when `notify = true`)
- `Continue policy off for <project>: <why>` (once per session)

## Audit view

- **Rows:** a waiting item's row starts with `?`. An automatic reply's outcome is prefixed `auto ·`. A `decision` entry shows `proposed` or `asked: <reason>`.
- **Keys:** `A` toggles "automatic replies only". It combines with the project and feature filter, and the header shows it (`… · auto only`). `p`, `a` and `q` are as in 006.

---

## Amendment after dogfooding (2026-12-05)

Replaces the policy wording above ([research](../research.md) R19, R20; [rules contract](rules.md)).

- **Suffixes:** `→ judging…`, `→ would reply S1`, `→ would ask`, `→ asked you` (auto). Dashboard line: `Judge replied to <agent> (<feature>) with S1 <age> ago`, at most 3, last 10 minutes.
- **Dashboard keys:** `R` opens the rules view. The hint line gains `[R] rules`.
- **Inbox view, judge lines:**

```text
Waiting for a reply (reported by the agent, read by: ai judge)
  Done with T002. Should I continue with the next task?
Judge (show only): would reply with S1 "Yes, continue with the next task in tasks.md."
  rule S1: asks only whether to continue with the planned work …
  reason (from ai, derived): asks only whether to go on with T003
  facts: phase Task list present · next task T003 Ask the developer whether …
Keys: t reply · y accept · m save as rule · s skip · f open pane
```

  Asked: `Judge (<mode>): asks you — <reason text>`, and `suggested kind (derived): <kind>` when given. Judge off: no judge lines, `read by: <adapter> adapter`.
- **Inbox keys:** `m` starts the save flow on a waiting item. `y` as before, with the D4 notices.
- **After a reply the judge left to the developer:** the learning offer (rules contract).
- **Notices added:** `Judge replied to <agent> with S1: <reply>`; `Judge asks you about <agent>: <reason>`; `Judge off for <project>: <why>` (once); `Rules: <file> is not valid (<why>); its rules are not used.` (once); `Rule P3 saved: <kind> → <reply>`.
- **Audit view:** `rule` rows (`rule · P3 saved: "<kind>" → "<reply>"`); `m` on a reply row starts the save flow; `A` shows replies by the judge (and by the first version's policy).

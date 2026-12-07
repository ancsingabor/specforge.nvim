# Reply rules contract (slice 007, amended)

The store, the files and the rules view ([research](../research.md) R16, R19; spec FR-018).

## Files

| File | Holds |
| --- | --- |
| `stdpath('state')/specforge/rules/shared.json` | The shared list, used in every project with the judge on |
| `stdpath('state')/specforge/rules/<sha256 of the canonical main checkout>.json` | One project's list, shared by all its worktrees |

Folder `0700`, files `0600`, atomic writes. Never in a repository. Format:

```json
{ "v": 1, "project": "shared", "next": 2,
  "rules": [ { "id": "S1", "kind": "asks only whether to continue with the planned work (the next task, the tests); never a destructive or out-of-plan step",
               "reply": "Yes, continue with the next task in tasks.md.", "plan": true, "enabled": true,
               "made": { "time": "2026-12-05T15:00:00Z", "by": "starter" }, "changed": null } ] }
```

- IDs: `S<n>` (shared) and `P<n>` (project), from `next`, never reused.
- `kind`: one line, 1–200 characters. `reply`: one line, 1–500 characters, no control character. `plan`: the rule needs a known feature with a next unchecked task (FR-011).
- A missing `shared.json` means the starter rule only (in memory until the first change). A missing project file means an empty list.
- An unreadable or invalid file: one notice per session, `Rules: <file> is not valid (<why>); its rules are not used.` The list is skipped and saving into it is refused. The file is never rewritten by SpecForge until the developer fixes or deletes it.

## Module `specforge.rules`

| Function | Returns |
| --- | --- |
| `lists(project_main)` | `{shared = {rules, error}, project = {rules, error}}` (read and validated now) |
| `enabled(project_main)` | The enabled rules of both lists, `{id, kind, reply, plan, list}` |
| `find(project_main, id)` | One rule, or nil |
| `save(project_main\|'shared', {kind, reply, plan})` | The new rule, or `nil, err`; writes a `rule` audit record (`action = "save"`) first |
| `update(list, id, changes)` | Changes `kind`, `reply`, `plan` or `enabled`; a `rule` record with `before` and `after` |
| `delete(list, id)` | A `rule` record with `before` |

## Learning

- **Offer** (once, after a developer reply is `sent` on a waiting item the judge left to them because no rule was named or the judge could not decide (reason `no_rule`, `rule_unknown`, `question_not_found`, `judge_error`, `judge_timeout` or `judge_invalid`), judge on; never when a named rule was stopped by a check or limit, Review 1 L3 and Review 2 L-b): `Answer questions like this automatically next time?` → `Not now` / `Save as a rule…` (`Not now` first, so a stray Enter saves nothing; dogfooding T070).
- **Save flow** (from the offer, `m` on a waiting item in the inbox, or `m` on a reply row in the audit view):
  1. `Kind of question:` prefilled with the judge's suggested kind, or the question;
  2. `Reply:` prefilled with the reply sent, or empty;
  3. `Continues the plan (needs a next task)?` `No` / `Yes`;
  4. `Save to:` `This project` / `All projects`.
  5. Only when the kind or reply contains a destructive word (push, delete, remove, drop, reset, force, overwrite, deploy, release, migrate, production, credential, secret): `This rule names a risky step. Save anyway?` `Save` / `Cancel`.
  Cancel at any step saves nothing. On success: `Rule P3 saved: <kind> → <reply>`. The same warning applies to edits in the rules view.

## Rules view

`R` on the dashboard opens it (a scratch buffer, like the audit view):

```text
SpecForge rules — shared and per project (S = all projects, P = this project)
[j/k] move  [e] kind  [r] reply  [c] continues plan  [t] on/off  [D] delete  [q] close

Shared
  S1 ✓ plan  asks only whether to continue with the planned work … → "Yes, continue with the next task in tasks.md."
sf-dogfood  (/Users/…/sf-dogfood)
  P1 ✓       asks which file a scratch line goes into → "Use scratch-a.txt."
  P2 ✗       asks whether to commit → "No, do not commit."
```

`✓` enabled, `✗` disabled. Edits use `vim.ui.input` and the same validation; `D` asks `Delete P2?` first. An invalid file shows its notice in place of its rules.

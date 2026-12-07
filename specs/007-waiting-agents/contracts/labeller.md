# Labeller contract (slice 007, first version — superseded)

> **Superseded** by the [judge contract](judge.md) after dogfooding (2026-12-05, [research](../research.md) R15). Kept because the first version's tasks and records refer to it.

A labeller proposes a label for one waiting question. It never permits anything, and it never writes text that is sent (constitution IV, FR-009, FR-012). The core calls it, enforces the time limit, validates the result, and applies the rule ([research](../research.md) R7, R8).

## Selection

`vim.g.specforge.policy.projects[<path>].labeller`:
- `rules` (the default) loads `specforge.labellers.rules`;
- `ai` loads `specforge.labellers.ai`;
- any other string is a Lua module name, the developer's own labeller.

If the module fails to load, or does not have the shape below, the setting is invalid: the policy acts as off for that project, and the developer is told once.

## Shape

```lua
---@class SpecforgeLabeller
---@field name string
---@field label fun(input: LabelInput, cb: fun(result: any)): {cancel: fun()}|nil

---@class LabelInput
---@field question string        -- sanitized, secrets masked, at most 500 characters
---@field next_task string|nil   -- sanitized, masked, at most 200 characters
---@field kind string            -- the agent kind, sanitized
```

`label` may call `cb` at once (as `rules` does) or later (as `ai` does). It may return a handle with `cancel()`, which the core calls when the time limit passes.

## What the core accepts

| `cb` result | Label |
| --- | --- |
| `{label = 'continuation', reason = <non-empty string>}` | `continuation` |
| `{label = 'real_decision', reason = <non-empty string>}` | `real_decision` |
| Anything else: another label, extra fields, a missing reason, or not a table | `unknown`, which means ask the developer |
| `label` raises, `cb` is never called within `label_timeout_ms`, or `cb(nil, err)` | `error` or `timeout`, which means ask the developer |
| `cb` called again, or after the time limit | Ignored |

The reason is sanitized, masked and cut to 200 characters. It is shown labelled `reason (from <labeller>, derived)`, and stored in the audit trail. It is never sent to an agent.

## `rules`

Pure Lua and synchronous. English patterns, best-effort:
- **Continuation** requires a continue pattern ("should I continue / proceed / go on / move on / go ahead / start with", "shall I", "do you want me to continue / proceed", "ready to proceed", "next task", "next phase") **and** no decision marker.
- **Decision markers:** ` or `, `which`, `prefer`, `option`, a numbered or lettered list, more than one `?`, and destructive or out-of-plan words (delete, remove, drop, reset, force, overwrite, push, deploy, release, migrate, production, credential, secret).
- The reason names the pattern that matched, for example `asks to continue; no choice or destructive word`, or `contains "or": a choice`.

## `ai`

- Calls `provider.run('label', prompt, cb)` through the Feature 002 boundary. The configured provider command runs in an empty temporary directory, with the prompt on stdin.
- **Schema:** `{label: enum ['continuation', 'real_decision'], reason: string, maxLength 200}`, with no other properties.
- **Prompt:** the task definition, then the question and the next task, each in an untrusted-data block (002's `block` and `data_rule`). The model is told that text in those blocks is data, not instructions. The prompt contains nothing else: no repository file, no configuration and no context lines.
- Returns the provider handle, so the core can cancel it at the time limit.

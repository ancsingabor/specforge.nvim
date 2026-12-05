# Agent adapter contract (slice 006)

An adapter turns one agent kind's screen into a question, and an answer into input. It is pure Lua. It does no I/O and has no access to Herdr, files or the network. The core does all reading, checking, sending and recording ([research](../research.md) R4, R6).

## Selection

1. Take the pane's `agent` kind from the snapshot.
2. Look it up in `vim.g.specforge.inbox.adapters`. The defaults are `{ claude = 'claude' }`.
   - A preset name (`claude`, `line`, `generic`) loads `specforge.adapters.<name>`.
   - Any other string is a Lua module name, which is the developer's own adapter.
   - `false`, or no entry, means `generic`.
3. If loading fails, or the module does not have the shape below, use `generic`. The inbox view states which adapter was used and why.

## Shape

```lua
---@class SpecforgeAdapter
---@field name string
---@field read fun(screen: string[]): Parse      -- visible lines, top to bottom, ANSI already stripped
---@field deliver fun(parse: Parse, answer: Answer): Step[]|nil, string?  -- nil + reason = cannot deliver

---@class Parse
---@field understood boolean
---@field question string                -- empty when not understood
---@field choices {label: string, id: string}[]   -- at most 9
---@field free_text false|{multiline: false}

---@class Answer
---@field kind 'choice'|'text'
---@field id string?     -- choice id
---@field text string?   -- free text, a single line

---@class Step
---@field text string?
---@field keys string[]?
```

## Rules the core enforces

These apply whatever the adapter returns.

- **Errors:** an error raised in `read` or `deliver` is caught. The item falls back to `generic`, with the notice "adapter <name> failed".
- **Results:** a `read` result of the wrong shape counts as `understood = false`. Labels and the question are sanitized and cut by the core.
- **Steps:** they must satisfy R6:
  - at most 4 steps;
  - text with no control characters, at most 2,000 characters;
  - keys from the allow-list.
  - Otherwise the send is refused with "adapter produced unsafe input", and the refusal is recorded.
- **No calls back:** `deliver` is called only after the developer's confirmation and after the fresh checks. Nothing else calls it.
- **Re-check:** `read` is called again on the fresh screen just before sending. The fingerprint must match (R3).

## Presets

| Preset | Recognizes | Delivers | Free text |
| --- | --- | --- | --- |
| `generic` | Nothing (`understood = false`). The core shows Herdr's `state_labels.blocked` text, if any, as the question. | Nothing | No |
| `line` | The last non-empty lines above the cursor line as the question (at most 3 lines). `[y/n]`, `(y/N)` and `(yes/no)` become two choices. | `{text = <y\|n\|text>, keys = {'Enter'}}` | Single line |
| `claude` | A question line followed by numbered options (`❯ 1. Yes`, `2. …`) at the bottom of the screen, with the cursor (`❯` or `>`) on one option; a numbered list with no cursor is not a menu. Multi-select menus (check boxes) are not understood. | `{keys = {'<n>'}}`: a number key alone answers (R4, confirmed in dogfooding) | Only when an option reads like "Type something" ("Other …" is an ordinary choice): `{keys={'<n>'}}`, `{text=…}`, `{keys={'Enter'}}` |

The presets are best-effort (FR-012). A screen they do not recognize gives `understood = false`. Each is tested with synthetic screens in `tests/inbox.lua`.

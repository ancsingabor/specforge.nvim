# Agent adapter contract (slice 007)

This extends the [006 adapter contract](../../006-inbox/contracts/adapter.md). Selection, purity (no I/O, no Herdr, no files, no network) and the core's checks are unchanged ([research](../research.md) R4).

## Added functions (both optional)

```lua
---@field read_waiting fun(screen: string[]): WaitingParse     -- visible lines, top to bottom, ANSI stripped
---@field deliver_reply fun(wparse: WaitingParse, text: string): Step[]|nil, string?

---@class WaitingParse
---@field waiting boolean   -- true only when the last message asks the developer something
---@field question string   -- empty when not waiting; at most 6 lines
```

- `read_waiting` is called only for agents Herdr reports as `idle` or `done`, and never for blocked ones.
- `deliver_reply` is called only after the developer's confirmation, or after a `send` outcome in auto mode, and only once the fresh checks pass. `text` is a single line with no control characters: the developer's reply, or the project's fixed reply.

## Fallbacks the core applies

| Case | Behaviour |
| --- | --- |
| Adapter has no `read_waiting` | The generic `read_waiting` is used |
| Adapter has no `deliver_reply` | The generic `deliver_reply` is used |
| `read_waiting` raises or returns the wrong shape | Treated as `waiting = false`. The agent gets no item, and the developer is not interrupted by a broken adapter. |
| `deliver_reply` raises, returns nil, or returns unsafe steps | Refused. The reason is recorded (`adapter_error` or `unsafe_input`), as in 006. |

The core sanitizes `question`, cuts it to 6 lines and 500 characters, and computes the fingerprint from it. The step rules of 006 R6 apply unchanged: at most 4 steps, text with no control characters and at most 2,000 characters, and keys from the allow-list.

## Presets

| Preset | `read_waiting` | `deliver_reply` |
| --- | --- | --- |
| `generic` | Drops rule and box lines and bare prompt markers (`>`, `❯`, `›`, `$`, `%`, `#`). Takes the last line ending in `?` (after trailing `"')]` characters) among the last 6 remaining lines. The question is that line and up to 2 lines of its paragraph above it. | `{ {text = text, keys = {'Enter'}} }` |
| `line` | As `generic` | As `generic` |
| `claude` | Finds the input box at the bottom: the last ruled or boxed block containing a `>` prompt line, within the last 12 lines. Takes the assistant message above it, from the last `⏺` marker. It is waiting when that message's last paragraph has a line ending in `?`; the question is that paragraph, at most 6 lines. A screen with a numbered choice menu is never waiting (that is a blocked prompt, 006). | `{ {text = text}, {keys = {'Enter'}} }` |

All presets are best-effort (FR-003). They are tested in A2 with synthetic screens, including:
- a summary with no question;
- a question in a code block above the last paragraph;
- a question followed by a status line;
- "? for shortcuts" under the input box;
- a non-English question.

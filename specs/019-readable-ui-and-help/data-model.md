# Data Model: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [UI contract](contracts/ui.md) · [Judge sharing contract](contracts/judge-sharing.md)

Nothing here is a new kind of stored data, except the holder file. Everything else lives in memory or is a render-time value.

## Named style

| Field | Meaning |
| --- | --- |
| `name` | the group name (`SpecForgeSection`, …) |
| `role` | what it marks ([contracts/ui.md](contracts/ui.md)) |
| `herdr` | `{ dark = attrs, light = attrs }` with Herdr theme values, used when `termguicolors` is on |
| `colorscheme` | a link to a standard group |

Rules: defined with `default = true`. Defined again on `ColorScheme` only when the group is empty or still holds what SpecForge last set (the 008 rule). Never referenced by a hex value outside `ui.lua`.

## Separator

`{ title, width }` → one buffer line plus two marks (title and rule). It is not stored. A view's separator lines are known by their row index, so `j`/`k` skip them like any line without an item.

## Key hint

`{ key, action_id }` → `[key] word`. `word = ui.ACTIONS[action_id]`. Every view's hint list is a constant table, which the help page's Keys part also reads.

## Wrapped text

`ui.wrap(text, width, first, hang)` → lines. The lines' words, joined, equal `text`'s words (FR-017). A line marked `whole` is never cut by a view's final width pass.

## Waiting parse (additions to 007's `wparse`)

| Field | Meaning | Stored? |
| --- | --- | --- |
| `turn` (new, optional) | the lines of the agent's last message, from the adapter (`claude`: `⏺` to the input box) | no: memory only; not in the fingerprint, the audit or the judge input |
| `source` | `'adapter'` or `'judge'` (as today) | as today |

Band lines = `turn`, if any (at most `question_lines`, the last ones), else `question`'s lines.

## Agent row view (additions)

| Field | From |
| --- | --- |
| `tab_number` | `snapshot.tabs[tab_id == pane.tab_id].number` |
| `tab_label` | the same tab's `label`, used when it is not empty and not `tostring(number)` |
| `tab_panes` | the same tab's `pane_count` |
| `workspace_label` | as today (004) |

## Judge holder (new file, R9)

`judge/<sha256(project)>.holder`, JSON:

| Field | Type | Rule |
| --- | --- | --- |
| `pid` | number | must equal the lock's PID and be alive, else the file is ignored |
| `pane_id` | string or null | the holder's `HERDR_PANE_ID` |
| `project` | string | the main checkout path |
| `time` | number | epoch seconds of the write |

Lifecycle: written on acquire (atomically, mode 0600), and again when `pane_id` becomes known. Removed on release and on exit. A stale file (dead PID) is ignored, and replaced by the next holder.

## Judge header (render-time)

For each registered project with the judge on, the header records `{ project_name, mode, where }`, where `where` is `here`, `{ tab = <workspace label> }`, `{ pid = n }` or `not_started`. Projects are grouped by `where`, in registry order.

## Follow (new, memory only, R10)

| Field | Meaning |
| --- | --- |
| `pane_id` | the agent's pane |
| `completion` | the turn's completion marker |
| `project` | the main checkout whose lock is held elsewhere |
| `since` | when the turn ended (for the item's age) |

States: `pending` → `shown` (a matching `decision` record with outcome proposed/asked, and its question on screen) → ended. It ends from `pending` when the turn was already answered or judge-sent. It ends from any state when the pane works, blocks or ends, or a new completion appears. When this Neovim takes the lock, a `pending` follow ends, and a `shown` one ends but leaves its item listed as a restored item (decision kept, `shared = false`) until its turn ends. A registry change that places agents in a newly known project starts follows for their finished, unrecognised turns. A `shown` follow updates its decision when a newer `decision` record of the same completion appears (re-judge).

## Waiting item (additions)

| Field | Meaning |
| --- | --- |
| `shared` | true for an item listed from another tab's decision; its details say where the judge runs |
| `skipped` | (as today) per Neovim: a skip in one tab does not skip in another |

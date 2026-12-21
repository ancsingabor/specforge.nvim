# Contract: UI (styles, separators, key hints, rows, help)

**Feature** 019-readable-ui-and-help · [Specification](../spec.md) · [UX design](../design.md) · [Research](../research.md)

## Configuration

```lua
vim.g.specforge = {
  ui = {
    preset = 'herdr',        -- 'herdr' (default) or 'colorscheme' (research R2)
  },
  inbox = {
    question_lines = 40,     -- the band's maximum height (research R5); other inbox settings unchanged
  },
}
```

An unknown preset is treated as `'colorscheme'`, with one `vim.notify` warning per session.

## Named styles

008's groups are unchanged, except that `SpecForgeUnregistered` and `SpecForgeStale` get this slice's defaults. New groups, all defined with `default = true` and defined again on `ColorScheme`:

| Group | Role | `herdr` preset (dark / light) | `colorscheme` preset |
| --- | --- | --- | --- |
| `SpecForgeSection` | separator title | bold, fg `text` | `Title` |
| `SpecForgeRule` | separator rule characters | fg `overlay0` | `NonText` |
| `SpecForgeKey` | `[key]` part of a hint | bold, fg `mauve` | `Special` |
| `SpecForgeKeyAction` | the action word | fg `subtext0` | `Normal` |
| `SpecForgeProject` | project row name | bold, fg `text` | `Directory` + bold |
| `SpecForgeFeature` | feature id (no live agent) | fg `text` | `Normal` |
| `SpecForgePhaseFile` | artifact rows | = `SpecForgeDim` | `SpecForgeDim` |
| `SpecForgeWorkspace` | workspace row's `workspace "<label>"` | bold, fg `blue` | `Function` |
| `SpecForgeTab` | `tab 2 "<label>"` | fg `blue` | `Identifier` |
| `SpecForgePane` | the agent's name on its row | fg `subtext0` | `Normal` |
| `SpecForgeQuestionBar` | the band's `▌` | fg `mauve` | `Special` |
| `SpecForgeJudge` | judge rule `│`, `judge`, `auto`, the header's judge part | fg `teal` | `DiagnosticHint` |
| `SpecForgeJudgeLabel` | `reason (derived):`, `facts:` labels | fg `overlay0` | `SpecForgeDim` |
| `SpecForgeReply` | a sent reply (audit, "Judge replied") | fg `green` | `String` |
| `SpecForgeOk` | `confirmed` | fg `green` | `DiagnosticOk` |
| `SpecForgeWarn` | `not confirmed`, `refused`, `OUTDATED`, `UNCERTAIN`, the missed-events warning | fg `yellow` | `DiagnosticWarn` |
| `SpecForgeBuiltin` | the ` built-in` tag after S1 | fg `overlay0` | `SpecForgeDim` |
| `SpecForgeHelpBorder` | the help float's border and title | fg `overlay0` | `FloatBorder` |
| `SpecForgeStale` | (016) age of old data | fg `peach` | `DiagnosticWarn` |
| `SpecForgeUnregistered` | (017) a worktree not registered yet | fg `overlay0` | `SpecForgeDim` |

`SpecForgeQuestion` (the band) keeps 008's computed default (`Visual`'s background, bold) under `colorscheme`. Under `herdr` it gets bg `surface0` and is bold. `SpecForgeAgentText` becomes fg `subtext0`, italic, under `herdr`.

Token values come from Herdr's `catppuccin` theme (`vim.o.background == 'dark'`) and `catppuccin-latte` (`'light'`). With `termguicolors` off, the `herdr` preset uses the `colorscheme` links. Every new group appears in the help page's colour legend with a sample.

Marks are placed only from SpecForge's own layout, never from what agent text contains (008 FR-010). Inline virtual text (`▌`, `│`) is never part of the buffer text.

## `ui.separator(title, width)` → line, marks

- `──── <title> ` followed by `─` up to `width - 1` display cells.
- `title` in `SpecForgeSection`, rule characters in `SpecForgeRule`.
- `width < #title + 6`: the title is cut at a word boundary with `…`. `width < 12`: the rule alone.
- Callers add one empty line before (except at the top of a view) and one after.

Titles by view:

| View | Parts, in order |
| --- | --- |
| Dashboard | (header, no title), `Inbox (<n>)` when there is anything, `Projects`, `Messages` when there are any |
| Inbox | (header and list, no title), `Question` (or `Blocked` for a 006 prompt), `Judge` when there is a decision or a judge line, `Agent output (not stored)` |
| Audit | one per project: `<project name>` (or `Outside registered projects`) |
| Rules | `Built-in`, `All projects`, then one per project: `<project name>` |
| Usage | `Today`, `By project`, `By kind` (the usage view's existing groups) |
| Help | `Quick start`, `Keys`, `Colours`, `Words` |

## `ui.wrap(text, width, first, hang)` → lines

Splits `text` at spaces so that each line, including its prefix, fits in `width`. `first` is the first line's prefix and `hang` the continuation prefix (`first` plus two spaces). A word longer than the room is split at the room. Nothing is dropped: the joined words equal the input words. Used by question lines, judge lines (reason, suggested kind, facts), the dashboard's judge header and help text.

## `ui.keys(list, width)` → lines, marks

`list` = `{ {key, action_id}, … }`. Each hint renders as `[key] <word>`, with hints two spaces apart, wrapped between hints only. `[key]` is in `SpecForgeKey` and `<word>` in `SpecForgeKeyAction`. `<word>` comes from `ui.ACTIONS[action_id]`:

| action_id | word | action_id | word |
| --- | --- | --- | --- |
| `move` | move | `select` | select |
| `open` | open | `answer` | answer |
| `reply` | reply | `accept` | accept |
| `rule` | rule | `skip` | skip |
| `pane` | pane | | |
| `audit` | audit | `rules` | rules |
| `usage` | usage | `inbox` | inbox |
| `vocabulary` | vocabulary | `help` | help |
| `close` | close | `refresh` | refresh |
| `add` | add | `register_all` | register all |
| `discover` | discover | `remove` | remove |
| `new_feature` | new feature | `workspace` | workspace |
| `agent` | agent | `close_ws` | close ws |
| `edit_kind` | kind | `edit_reply` | reply text |
| `plan` | continues plan | `toggle` | on/off |
| `delete` | delete | `restore` | restore starter |
| `next_project` | next project | `all` | all |
| `auto_only` | auto only | `clear` | clear |
| `explain` | explain | `explain_again` | explain again |
| `brief` | file brief | `brief_again` | new brief |
| `next_part` | next part | `prev_part` | previous part |

One key, one word: `f` is `pane` in the dashboard and the inbox alike. A test fails on any hint text outside `ui.keys` (U6).

## Row grammar (dashboard)

| Row | Text | Styles |
| --- | --- | --- |
| Project | `▸ <name>  <path>  [<branch>]  <status> · agents: <roll-up>` | name `SpecForgeProject`; status as today; stale age `SpecForgeStale` |
| Unregistered worktree (017) | `▸ <name>  not registered · [a] register  [D] register all` | whole row `SpecForgeUnregistered`, keys by `ui.keys` |
| Feature | `▸ <id>  <phase> — … · agents: …` | id `SpecForgeFeatureActive` with a live agent, else `SpecForgeFeature` |
| Phase file | `<label> (<file>)  <state>` | `SpecForgePhaseFile` |
| Workspace | `workspace "<label>" · <worktree> · complete` or `· missing: …`; `workspace — none ([w] open one)` | `workspace "<label>"` in `SpecForgeWorkspace` |
| Agent | `<name> · tab <n>[ "<tab label>"][ · <k> panes] · <state>  [by tag]` plus existing suffixes | name `SpecForgePane`, `tab …` `SpecForgeTab`, state 008 |

Raw Herdr IDs (`w1H`, `w1H:p2`) appear in no row (research R4). When the tab cannot be found in the snapshot, the agent row shows `tab ?`.

## Header: where the judge runs

One line (wrapped by `ui.wrap`) after the Herdr line, only when the judge is on for at least one registered project:

- `judge: here (show for a, auto for b)`
- `judge: in the <workspace label> tab (show for c)` or `judge: in another SpecForge (PID <pid>) (…)`
- `judge: not started for d (starts at the next finished turn)`
- Groups are joined by ` · `. The judge part is in `SpecForgeJudge`.

## Help page (`?`)

- A floating window, centred, `min(84, columns - 4)` wide and `floor(0.9 * lines)` high, with a rounded border in `SpecForgeHelpBorder` and the title ` SpecForge help `.
- The first line is `ui.keys({{'q','close'},{']]','next_part'},{'[[','prev_part'}})`, followed by an empty line and then the four parts.
- **Quick start**: the four numbered steps in [design.md](../design.md), worded exactly as there.
- **Keys**: one group per view (Dashboard, Inbox, Rules, Audit, Usage, Vocabulary, Reader, Help), each from the view's own `ui.keys` list.
- **Colours**: every named group with a sample in its style and one line of meaning (008's legend plus the new groups).
- **Words**: `complete`, `missing: …`, `[by tag]`, `[by branch]`, `[by current feature]`, `observed 17 h ago`, a dimmed worktree, `judge: off (project unknown)`, `judge: here` / `in the … tab`, `S1 built-in` (and `S` to restore it), `Herdr: <name>`, and `SpecForge model calls today`.
- The cursor starts on line 1. `q`, `?` and `Esc` close the page; `]]` and `[[` move to the next and previous separator line.
- The README's "Quick start" section has the same four steps, word for word, and its key table lists the same keys (U14).

# Research: UX Improvements (008)

Sources: the code on `main` at `f6244cc`, the 004–007 contracts, and the maintainer's dogfooding notes. No new Herdr method is used.

## R1 — How styles are applied

- **Decision:** add one small module, `lua/specforge/ui.lua`. It:
  - defines the named styles with `nvim_set_hl(0, name, { link = …, default = true })`;
  - defines them again on the `ColorScheme` autocommand;
  - offers `ui.apply(buf, ns, marks)`, which clears one namespace and sets one extmark (`hl_group`) for each `{ line, col_start, col_end, group }`.

  The dashboard's `build()` and the inbox's `_render_view()` collect marks next to their lines. `render()` applies them right after `nvim_buf_set_lines`.
- **Rationale:**
  - `default = true` means a definition by the developer or the colourscheme wins (FR-002).
  - Defining the styles again on `ColorScheme` restores them after `:hi clear` (Edge Cases).
  - Marks are computed where the text is placed, so styling depends only on position, never on what the agent wrote (FR-010).
  - One extmark per role is the bundled API. No dependency is needed (VII).
- **Alternatives considered:**
  - `:syntax` match rules: they match on content, so agent text could imitate SpecForge's markers, which violates FR-010.
  - `matchaddpos`: it belongs to the window, not the buffer, and is lost when the window closes.

## R2 — The question style: a background band plus bold

- **Decision:** `SpecForgeQuestion` cannot be a plain link, because a link cannot add bold. `ui.lua` therefore builds it from the current `Visual` group: it takes `Visual`'s background, or `CursorLine`'s if `Visual` has none, and adds `bold = true`. It is rebuilt on `ColorScheme`. `default = true` alone would keep SpecForge's own stale band when a colourscheme does not run `:hi clear`, so `ui.lua` remembers the attributes it last set: if the group still holds exactly those (or nothing), it is redefined without `default`; if it holds anything else, that is the developer's or the colourscheme's definition and is left alone (FR-002). The mark covers the whole line (`line_hl_group`), so a wrapped question reads as one band (clarification Q1).
- **Rationale:** this keeps the spirit of "follows the colourscheme" (FR-001) and gives the clarified look in any theme.
- **Alternative considered:** two stacked groups, a `Visual` line highlight plus a bold text highlight. Rejected: two marks per line, and it looks the same.

## R3 — Default links

| Style | Default | Used on |
| --- | --- | --- |
| `SpecForgeAgentBlocked` | `DiagnosticError` | the state word; the `!` mark in the inbox |
| `SpecForgeAgentWaiting` | `DiagnosticWarn` | the `?` mark and "waiting" |
| `SpecForgeAgentWorking` | `DiagnosticInfo` | the state word |
| `SpecForgeAgentStarting` | `DiagnosticHint` | the state word |
| `SpecForgeAgentIdle`, `SpecForgeAgentDone` | `DiagnosticOk` | the state word |
| `SpecForgeAgentUnknown`, `SpecForgeAgentEnded` | `Comment` | the state word |
| `SpecForgeFeatureActive` | `Title` | the feature id of a feature with a live agent |
| `SpecForgeDim` | `Comment` | artifact rows; the Herdr workspace name |
| `SpecForgeAgentText` | `Comment` | choices, recent output and context in the inbox |
| `SpecForgeQuestion` | built from `Visual` + bold (R2) | question lines and the dashboard's question excerpt |

**"Feature with agents" (left open in clarification):** only the feature id gets the style, not the whole row. A coloured whole row would compete with the state colours on the same line, and with the phase text.

**"Live agent":** any state other than `ended`.

## R4 — When to type the start line

- **Decision:** add a new start step, `start_line`, after `agent` and `focus` in `workspaces.start`. Only `n` → "Start with agent" adds it (clarification Q5). The step runs inside the same action token. It:
  1. resolves the template (R5). With no template it is skipped, with the reason "no start line for this agent";
  2. polls `herdr.fresh_snapshot` every 500 ms, for up to `START_LINE_READY_MS` = 30 s, until the new agent's pane reports `idle` or `done` with `launch_pending` false. Herdr shows an idle agent in an unfocused pane as `done` (006 live finding), which happens as soon as the developer switches back to Neovim. `working`, `starting` and `unknown` keep it polling, since an agent can look busy while it boots. It gives up at once on `blocked`, `ended`, a missing pane, or a snapshot error (Herdr went away);
  3. if the agent's adapter defines `start_ready(screen)`, reads the pane (`visible`) once and asks it. The `claude` preset says yes only when its input box is at the bottom and no numbered menu is shown;
  4. sends one `pane.send_input { pane_id, text = line }`, with no `keys`, so nothing is submitted.

  `blocked`, `ended`, a missing pane, a snapshot error, the time-out, a `start_ready` "no", or a send error makes the step **skipped** with a reason. It is never failed. The rest of the start stays valid, and the dashboard copies the line to the register (FR-014). There is no retry (III).
- **Rationale:**
  - **Safety:** a new worktree can make Claude Code show its folder-trust menu first. In Claude Code's menus a number key answers at once (006 R4, confirmed). Feature names hold digits (`012-…`), so typing into that menu could choose an option. Herdr reports such a menu as `blocked`, and the preset's `start_ready` double-checks. Typing therefore happens only into an empty input box.
  - **Agnostic:** the generic path needs only Herdr's state. The screen check is an optional preset function.
- **Alternatives considered:**
  - Sending right after `agent.start`: input could reach the shell or a menu.
  - Using `agent.prompt`: refused for self-reported agents (007 R1), and it submits.

## R5 — Where templates live

- **Decision:**
  - The preset module ships the default as `M.start_line`. `adapters/claude.lua` ships `'/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/{name} '`. `generic` and `line` ship none.
  - The developer may set `start_line` in their agent configuration (`vim.g.specforge.agent` or `project_agents[<checkout>]`), next to `kind` and `args`. That covers per preset (the configured kind) and per project (FR-012).
  - `start_line = ''` turns typing off. `validate_agent` accepts a string of at most 256 characters with no control characters.
  - `{name}` is replaced by the feature name. That name is already validated by `valid_name`, so it has no spaces or control characters.
  - The preset is picked like the inbox adapter: by agent kind, and not when the developer turned it off under `inbox.adapters`.
- **Rationale:** configuration stays in one place. Vendor text lives only in the preset (VII). Nothing is read from the repository (V).

## R6 — Focus after the start (spec correction)

- **Finding:** 005 FR-003 already focuses the new **Herdr workspace** at the end of every start (`step_focus`). So after `n`, Herdr already shows the new workspace and its agent. Clarification Q4 ("stay in the dashboard") assumed the dashboard stays on screen.
- **Decision:**
  - Keep 005's workspace focus unchanged.
  - Add no focus change of its own: SpecForge never focuses the agent's pane in Herdr.
  - In the Neovim dashboard, the cursor goes to the new agent's row (`g:<pane_id>`), or the feature row while the agent is not listed yet. The message says the line is waiting and that `f` opens the agent.

  FR-013 and Story 2 are worded to match. Where Herdr puts keyboard focus inside the new workspace is Herdr's behaviour, and dogfooding confirms it.

## R7 — The Herdr workspace name on agent rows (F2)

- **Decision:**
  - The snapshot's `workspaces[].label` is what Herdr's sidebar shows. `herdr.validate_snapshot` accepts it as an optional string.
  - `agents.build` adds `v.workspace_label`, sanitized and cut to 40 characters, to each view.
  - The dashboard adds `  · Herdr: <label>` (dimmed) to an agent row only when the label differs from `v.feature`. Agents under "Feature unknown" always differ.
  - A workspace with no label adds nothing.
- **Rationale:** this is clarification Q2. It uses data the snapshot already carries.

## R8 — Tests (lean)

Extend the existing suites, with no new suite:

| ID | Suite | Checks |
| --- | --- | --- |
| U1 | `tests/agents.lua` | Dashboard marks: each state's word has its style. An active feature's id is styled. Artifact rows are dimmed. A developer override wins and survives `:colorscheme`. |
| U2 | `tests/agents.lua` | F2: the Herdr label appears only when it differs. A long label is cut. |
| U3 | `tests/inbox.lua` | View marks: question lines (wrapped) use `SpecForgeQuestion`. Choices and context use `SpecForgeAgentText`. Headings, judge lines and keys use neither. Agent text containing `Keys:` gets no SpecForge style. The dashboard's excerpt is styled. |
| U4 | `tests/workspaces.lua` | F3, typed: the fake agent goes idle and exactly one `pane.send_input` arrives without keys. The cursor is on the agent row, and the message names `f`. |
| U5 | `tests/workspaces.lua` | F3, copied: three cases, no template, `blocked` agent, and a send error. No input or no further input arrives, the register holds the line, the message says why, and `A` types nothing. |

Q-live-008 in `tests/herdr_live.lua` sends a line without keys to a shell pane on the isolated Herdr, reads it back, and checks that no Enter was sent. Everything else is covered by dogfooding: SC-001, SC-002, SC-004, SC-005, and the Claude Code trust menu.

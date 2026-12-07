# Implementation Plan: UX Improvements

**Feature** 008-ux-improvements · **Date** 2026-12-07 · [Specification](spec.md)

## Summary

This slice adds styles and removes one manual step. It does not change any behaviour from 004–007.

- **Styles (F1, T5):** a new small `ui.lua` defines named `SpecForge…` styles with `default = true`, and defines them again on `ColorScheme`. It applies them as extmarks that the dashboard and the inbox collect next to their lines. Agent states use the diagnostic colours. A feature id with live agents uses `Title`. Artifact rows are dimmed. In the inbox, the question sits on a `Visual`-coloured band in bold, and other agent text is `Comment` (research R1–R3).
- **Start line (F3):** a new `start_line` step runs at the end of `n` → "Start with agent". It waits until Herdr reports the new agent `idle`, lets the preset check that its input box is empty, and types the template with `pane.send_input` and no keys. In every other case it is skipped and the line is copied, as today. The template comes from the preset (`claude` ships the `/speckit-specify …` line) or from the developer's agent configuration (R4, R5).
- **Workspace name (F2):** an agent row shows `· Herdr: <label>` (dimmed) when its Herdr workspace label differs from its feature (R7).
- **Spec correction (R6):** 005 already focuses the new Herdr workspace. FR-013 now says SpecForge adds no focus change of its own, and only places the dashboard cursor on the agent row.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2 on macOS. Bundled APIs only (`nvim_set_hl`, extmarks). No new dependency. |
| Herdr | 0.9.5, protocol 22. No new method. Uses `pane.send_input` (as 006 does), `pane.read`, and the snapshot. The workspace `label` is now read. |
| Spec Kit | Only the text of the `claude` preset's start line. No file access. |
| Storage | None new. The start line's step is recorded in the 005 action log. |
| Configuration | The optional `start_line` key in `vim.g.specforge.agent` and `project_agents[…]`. The developer's `:highlight` definitions. |
| Validation | U1–U5 in existing suites, Q-live-008, and dogfooding ([validation guide](quickstart.md)) |
| Performance | One extmark pass per render, for a few hundred lines. The start line waits at most 30 s, inside the start action. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. No artifact is written. | Unchanged. The start line only puts text in the agent's input, and the developer submits it. |
| II — local-first | Pass | Everything is local Neovim and Herdr. |
| III — deterministic coordination | Pass | The start line is gated on Herdr's state (`idle`, not launching) and on an optional screen check. It is never retried. The outcome is recorded and shown. |
| IV — bounded autonomy | Pass | Nothing is ever submitted to an agent. Typing happens only inside the developer-confirmed start, under the action token. A menu (`blocked`, or `start_ready` false) means nothing is typed, which avoids answering a folder-trust menu by accident (R4). |
| V — isolation and security | Pass | Agent text stays data: it is sanitized and styled by position only (FR-010). Templates come only from `vim.g` or the preset, never from the repository. Tests use an isolated `HOME` and the fake server. |
| VI — evidence-based completion | Pass | U1–U5, Q-live-008 and dogfooding cover every FR and SC. At most two reviews. |
| VII — replaceable integrations | Pass | Vendor text lives only in the `claude` preset. The core path needs no preset. New abstraction: `ui.lua`, justified by FR-001 and FR-002, since two views share the styles. |
| VIII — incremental delivery | Pass | One new module and small changes elsewhere. Dogfooded on sf-dogfood. |

There are no violations, so Complexity Tracking is omitted.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Styles contract](contracts/styles.md) · [Start-line contract](contracts/start-line.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/ui.lua`** (new):
  - `M.STYLES`;
  - `setup()` defines the styles, creates the `ColorScheme` autocommand, and builds `SpecForgeQuestion` from `Visual` (R2);
  - `apply(buf, marks)` uses the namespace `specforge_ui`;
  - `state_group(state)`.
- **`plugin/specforge.lua`:** calls `ui.setup()`.
- **`lua/specforge/dashboard.lua`:**
  - `add(text, row, marks)` in `build()`;
  - marks for the state word in `agent_text`, the feature id when its agents are live, artifact rows, the Inbox section's `!`/`?` mark and question excerpt (via `line_for`), and the Herdr suffix;
  - `render()` applies the marks;
  - after a start, focus and the message follow `out.start_line`, and `setreg` is used only when `copied` (R6).
- **`lua/specforge/inbox.lua`:**
  - `line_for` returns `text, qcol, qend`;
  - `_render_view` tags `add_question` lines, choices, context and blocked labels, and the list marks;
  - it applies the marks.
- **`lua/specforge/workspaces.lua`:**
  - `validate_agent` accepts `start_line`;
  - the new `step_start_line(name, cfg)` (R4), added to `start` only when there is an agent;
  - `START_LINE_READY_MS` and the polling interval;
  - `describe()` text for the step.
- **`lua/specforge/adapters/claude.lua`:** `M.start_line` and `M.start_ready(screen)`, reusing its input-box and menu helpers.
- **`lua/specforge/agents.lua`:** `workspace_label` on views (R7).
- **`lua/specforge/herdr.lua`:** the optional `workspaces[].label` in `validate_snapshot`.
- **`tests/agents.lua`** (U1, U2), **`tests/inbox.lua`** (U3), **`tests/workspaces.lua`** (U4, U5), **`tests/support.lua`** (a fake agent that goes `idle` after start, and a `blocked` variant), **`tests/herdr_live.lua`** (Q-live-008).
- **Docs:** the style names and the `start_line` key, documented in this slice's data model and contracts and in code comments, as 005 did for `project_agents` (there is no user manual yet).
- **`VISION.md`:** already updated by the spec (FR-018).

### Order

1. `ui.lua`, plus the plugin setup.
2. Dashboard marks (U1).
3. `agents` and `herdr` labels, and the F2 suffix (U2).
4. `line_for` and the inbox view marks (U3).
5. The `start_line` config, the claude preset functions, the step, and the dashboard outcome (U4, U5).
6. Q-live-008, the offline suite, and the docs.
7. Dogfooding (SC-001, SC-002, SC-004, SC-005), then Review 1 and Review 2.

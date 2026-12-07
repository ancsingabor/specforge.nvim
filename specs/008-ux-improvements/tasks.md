---
description: "Tasks for 008 UX Improvements"
---

# Tasks: UX Improvements

**Input**: [spec](spec.md), [plan](plan.md), [research](research.md), [data model](data-model.md), [styles contract](contracts/styles.md), [start-line contract](contracts/start-line.md), [validation guide](quickstart.md)

**Tests**: these are the lean checks U1–U5 from research R8, added to the existing suites, plus Q-live-008. No new suite. Each check comes before or with its implementation in its story.

**Format**: `- [ ] T### [P?] [US?] description with file path`. `[P]` means a different file with no unfinished dependency.

Story mapping (spec priority order): **US1** inbox question highlight (T5, P1) · **US2** start line (F3, P1) · **US3** dashboard colours (F1, P2) · **US4** Herdr workspace name (F2, P3).

## Phase 1: Setup

- [ ] T001 Create `lua/specforge/ui.lua` with the header comment (008, research R1–R3). Add `M.NS = vim.api.nvim_create_namespace('specforge_ui')` and `M.STYLES`, the ordered list of `{ name, link }` from [contracts/styles.md](contracts/styles.md):
  - `SpecForgeAgentBlocked`→`DiagnosticError`, `SpecForgeAgentWaiting`→`DiagnosticWarn`, `SpecForgeAgentWorking`→`DiagnosticInfo`, `SpecForgeAgentStarting`→`DiagnosticHint`;
  - `SpecForgeAgentIdle` and `SpecForgeAgentDone`→`DiagnosticOk`;
  - `SpecForgeAgentUnknown` and `SpecForgeAgentEnded`→`Comment`;
  - `SpecForgeFeatureActive`→`Title`, `SpecForgeDim`→`Comment`, `SpecForgeAgentText`→`Comment`.

## Phase 2: Foundational (blocks every story)

- [ ] T002 In `lua/specforge/ui.lua`, implement `M.setup()`:
  - for each style, `nvim_set_hl(0, name, { link = link, default = true })`;
  - build `SpecForgeQuestion` as `{ bg = <Visual's bg, else CursorLine's bg>, bold = true }`, read through `nvim_get_hl(0, { name = 'Visual', link = false })` (research R2). Remember the attributes last set: set the group (without `default`) only when it is empty or still equals them, so a developer's or colourscheme's definition wins and SpecForge's own band follows a new `Visual`;
  - create one `ColorScheme` autocommand in augroup `SpecForgeUI` (clear = true) that runs the same definitions again;
  - make it idempotent.
- [ ] T003 In `lua/specforge/ui.lua`, implement:
  - `M.apply(buf, marks)`: clear `M.NS` on `buf`, then for each mark `{ line, col_start, col_end, group }` set an extmark with `hl_group`, `end_col = col_end` and `priority = 200`. A mark with `whole_line = true` uses `line_hl_group = group` instead. Each call is wrapped in `pcall` so a stale line never errors;
  - `M.state_group(state)`, which maps the `agents.STATES` values to their style names, with nil for unknown values.
- [ ] T004 Call `require('specforge.ui').setup()` once at load in `plugin/specforge.lua`, before any view can open.

**Checkpoint**: the styles exist and `:hi SpecForgeAgentBlocked` shows the link.

## Phase 3: User Story 1 — Read the agent's question at a glance (P1) 🎯 MVP

**Goal**: in the inbox, the question is a bold band, other agent text is soft, and SpecForge's own text is plain (FR-007–FR-010, clarification Q1).
**Independent test**: U3 in `tests/inbox.lua`.

- [ ] T005 [US1] Add U3 to `tests/inbox.lua`, using the existing fake-server helpers:
  - open a blocked item with two choices and a long question that wraps, then a waiting item with judge lines;
  - read the extmarks in `ui.NS` with `nvim_buf_get_extmarks(..., { details = true })`;
  - assert that every question line, wrapped ones included, has `line_hl_group = 'SpecForgeQuestion'`, and that the line after the question does not;
  - assert that choice and context lines have `SpecForgeAgentText`;
  - assert that the heading, the `[j/k] …` hint, `Choices`, `Keys: …`, the judge lines and `Notice:` have neither style;
  - assert that agent text containing `Keys: x` is still styled `SpecForgeAgentText` or `SpecForgeQuestion`, never left plain as a SpecForge key line;
  - assert that the `!` and `?` list marks use `SpecForgeAgentBlocked` and `SpecForgeAgentWaiting`;
  - assert that the dashboard's Inbox line styles only the question excerpt with `SpecForgeQuestion`.
- [ ] T006 [US1] In `lua/specforge/inbox.lua` `M._render_view()`, add `marks` and a `tag(group, whole)` helper:
  - `add_question` lines get `{ whole_line = true, group = 'SpecForgeQuestion' }`, the empty-question placeholder included;
  - `Choices` items (`  %d  %s`) get `SpecForgeAgentText` from the column after the number;
  - every context line (recent output) and `it.blocked_label` get `SpecForgeAgentText` over their whole width;
  - list lines style the `M.mark(x)` character with `ui.state_group('blocked')`, or `SpecForgeAgentWaiting` for `?`.

  Call `ui.apply(V.buf, marks)` right after `nvim_buf_set_lines`. Marks come only from SpecForge's layout, never from what the text contains (FR-010).
- [ ] T007 [US1] In `lua/specforge/inbox.lua`, change `M.line_for(it)` to return `text, qcol, qend`: the 0-based byte start and end of `M.question_start(it)` inside the text, or nil when the excerpt is empty. Update every caller: `dashboard.lua` build, and the tests that compare `line_for` text.
- [ ] T008 [US1] In `lua/specforge/dashboard.lua` `build()`:
  - extend `add(text, row, marks)` so a line can carry marks; keep a `marks` list next to `lines`, and return it as the third value;
  - for each Inbox-section line, mark `[2 + qcol, 2 + qend)` with `SpecForgeQuestion`, cut to the fitted text when `fit()` shortened it, and mark the `!` or `?` at column 2;
  - in `render()`, call `ui.apply(S.buf, marks)` after setting the lines.

**Checkpoint**: U3 passes, and the inbox view and the dashboard's Inbox section show the question band.

## Phase 4: User Story 2 — Hand the next step to the new agent (P1)

**Goal**: after `n` → "Start with agent", the start line waits in the agent's input, not submitted. Every other case copies the line, as today (FR-011–FR-015, research R4–R6).
**Independent test**: U4 and U5 in `tests/workspaces.lua`.

- [ ] T009 [P] [US2] In `tests/support.lua`, let the fake server's `agent.start`:
  - move the agent through `launch_pending = true`, then `idle`, after a configurable delay (default 300 ms);
  - support `opts.after_start = 'blocked'`, which leaves it `blocked` with a numbered menu on its screen, and `opts.after_start = 'done'`, which reports `done` with an empty input box.

  Also make `pane.send_input` recordable and able to fail on demand, reusing the inbox's existing recording if there is one.
- [ ] T010 [US2] Add U4 to `tests/workspaces.lua`. Configure `agent = { kind = 'claude' }` and run a start with the agent. Assert:
  - exactly one `pane.send_input` to the agent's pane, with `text = '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> '` and no `keys`;
  - `out.start_line.state == 'typed'`;
  - the action log has the step `start_line` with `ok = true`;
  - the dashboard cursor row id is `g:<pane_id>`, the message contains "waiting in the agent's input" and "f", and the `"` register was not set by the start.
- [ ] T011 [US2] Add U5 to `tests/workspaces.lua`. Each case asserts `out.start_line.state == 'copied'`, `getreg('"')` equal to the line, a message containing "copied" and the reason, and a log step that is `skipped` with that reason. The cases are:
  - (a) `agent = { kind = 'generic-x' }` with no template: no `pane.send_input`;
  - (b) `start_line = ''`: no send;
  - (c) `after_start = 'blocked'`: no send, reason "not ready (blocked)";
  - (c2) `after_start = 'done'` (an idle agent in an unfocused pane): the line is typed, not copied;
  - (d) the send fails: one send, and no retry;
  - (e) `A` (`start_agent`) on an existing feature: no send and no register change.

  Also check that `start_line = 'x\n'` is refused by `agent_config` with a clear reason.
- [ ] T012 [P] [US2] In `lua/specforge/adapters/claude.lua`:
  - add `M.start_line = '/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/{name} '`, keeping the trailing space;
  - add `M.start_ready(screen)`, a pure function that returns true only when the input box (the ╭/╰ border lines used by `read_waiting`) is within `M.BOTTOM` lines of the bottom, its content line is empty apart from the prompt marker, and no numbered option line (the existing option parser) is in the bottom `M.BOTTOM` lines;
  - extend the header comment.
- [ ] T013 [US2] In `lua/specforge/workspaces.lua` `validate_agent`, accept an optional `start_line`: a string of at most 256 characters with no control characters (`%c`), else return the reason "agent start_line must be one line of at most 256 characters". Keep it in the returned config. Update the `agent_config` comment.
- [ ] T014 [US2] In `lua/specforge/workspaces.lua`, add `M.START_LINE_READY_MS = 30000`, `M.START_LINE_POLL_MS = 500` and `local function step_start_line(name, cfg)` per [contracts/start-line.md](contracts/start-line.md):
  1. Resolve the template: `cfg.start_line` if it is a string (`''` means skipped, "start line turned off"); else the preset module for `cfg.kind`, chosen the way `inbox.lua` picks adapters (not when `inbox.adapters[kind] == false`), and its `start_line`; else skipped, "no start line for this agent". Replace `{name}` with plain text.
  2. Poll `herdr.fresh_snapshot` through `await` until the pane's agent has `launch_pending ~= true` and `agent_status` is `idle` or `done` (Herdr shows an idle agent in an unfocused pane as `done`). Keep polling on `working`, `starting` and `unknown`. Stop early as skipped on `blocked`, `ended` or a missing pane, with reason "the agent was not ready (<state>)"; on a snapshot error with "Herdr went away (<error>)"; and after the time limit with "the agent was not ready within 30 s".
  3. If the preset has `start_ready`, run `herdr.read_pane(pane, 'visible')`. A falsy result means skipped, "the agent is showing a prompt or its input is not empty".
  4. Run `act(ctx.token, 'pane.send_input', { pane_id = pane, text = line })` with no `keys`. An error means skipped with `error_text(err)`. Never retry.

  Store `ctx.start_line = { state, line, pane_id, reason }`. Append the step after `step_focus()` in `M.start` only when `opts.agent`, and keep `ctx.root_pane` for it. Add `start_line = 'start line'` to `STEP_TEXT`, and include `ctx.start_line` in the outcome as `out.start_line`. If an earlier step failed, set `out.start_line = { state = 'copied', line = <resolved or default line>, reason = 'the start did not finish' }`.
- [ ] T015 [US2] In `lua/specforge/dashboard.lua` `confirm_start`'s result handler, replace the unconditional `setreg`:
  - **`typed`:** focus `'g:' .. pane_id` when that row exists, else the feature row, and show the message "Started <name>. The next step is waiting in the agent's input: press f on the agent to open it.";
  - **`copied`** (and any start without an agent but with a usable workspace): keep `setreg('"', line)`, and show the message "… Next step copied (<reason>): <line><describe the feature>". A start without an agent has no reason text;
  - keep `S.expanded` as today.

**Checkpoint**: U4 and U5 pass. `A` is unchanged.

## Phase 5: User Story 3 — Agent states and active features in colour (P2)

**Goal**: state words are coloured, active feature ids stand out, and artifact rows are dimmed (FR-001–FR-006, clarification Q3).
**Independent test**: U1 in `tests/agents.lua`.

- [ ] T016 [US3] Add U1 to `tests/agents.lua`, built from a fixed fake snapshot with one agent in each of `blocked`, `working`, `idle`, `done`, `starting`, `unknown` and `ended`, plus one feature without agents. Assert:
  - each agent row's state word range has `ui.state_group(state)`;
  - the active feature's id has `SpecForgeFeatureActive`, and the other feature's id does not;
  - artifact rows and the Constitution row have `SpecForgeDim`;
  - with `:hi SpecForgeAgentWorking guifg=#ff00ff` set after load, then `ui.setup()` run again, `nvim_get_hl` still returns the developer's colour, not the link (FR-002);
  - after `:colorscheme default`, every name in `ui.STYLES` and `SpecForgeQuestion` is defined again (Edge Cases).
- [ ] T017 [US3] In `lua/specforge/dashboard.lua`:
  - `agent_text(v, tail)` returns the text and the byte range of `v.state` in it;
  - `build()` adds `{ col, col + #state, ui.state_group(v.state) }`, shifted by the row's indent, for agent rows under features and under "Feature unknown";
  - on feature rows, mark the feature id range with `SpecForgeFeatureActive` when `feature_agents(path, f.id)` has any view whose `state ~= 'ended'` and agent rows are not uncertain;
  - mark artifact rows and the Constitution row with `SpecForgeDim` over the whole line.

  Leave the state counts on feature rows plain ([contracts/styles.md](contracts/styles.md)).

**Checkpoint**: U1 passes, and the dashboard is coloured.

## Phase 6: User Story 4 — Match SpecForge's view with Herdr's (P3)

**Goal**: an agent row names its Herdr workspace when the name differs from its feature (FR-016, clarification Q2).
**Independent test**: U2 in `tests/agents.lua`.

- [ ] T018 [P] [US4] In `lua/specforge/herdr.lua` `validate_snapshot`, accept an optional `workspaces[i].label`: if present it must be a string, else return `snapshot.workspaces[i].label`.
- [ ] T019 [US4] In `lua/specforge/agents.lua` `M.build`, map `workspace_id → label` next to `ws_token`, and set `v.workspace_label` to the sanitized label cut to 40 characters with `…`, or nil when it is empty or absent. Do this for every view, including views that ended and views outside registered checkouts.
- [ ] T020 [US4] In `lua/specforge/dashboard.lua` `build()`, append `'  · Herdr: ' .. v.workspace_label` to an agent row when `v.workspace_label` is set and differs from `v.feature`. Agents under "Feature unknown" always qualify. Mark that suffix with `SpecForgeDim`, before the tail, so the existing `[source]` or reason stays last.
- [ ] T021 [US4] Add U2 to `tests/agents.lua`:
  - an agent in a workspace labelled with its own feature name: no `Herdr:` text;
  - an agent in the repo-parent workspace labelled `sf-dogfood`, placed on feature `001-x`: `· Herdr: sf-dogfood`, dimmed;
  - a 60-character label is cut to 40 characters with `…`;
  - a label containing a control character is sanitized.

**Checkpoint**: U2 passes.

## Phase 7: Polish and cross-cutting concerns

- [ ] T022 [P] Add Q-live-008 to `tests/herdr_live.lua`, on the isolated Herdr only: in a plain shell pane, send `pane.send_input { text = 'echo sf-008-probe' }` with no keys. Read the pane (`visible`) and assert that the text is on the prompt line and that no output line `sf-008-probe` appears, meaning it was not run. Then clear the line with `keys = { 'C-u' }`, or close the pane.
- [ ] T023 [P] Code comments: document the style names and their defaults at the top of `lua/specforge/ui.lua`, and the `start_line` key (format, `{name}`, `''` = off, the preset default) next to `agent_config` in `lua/specforge/workspaces.lua` (plan: there is no user manual yet).
- [ ] T024 Run `tests/offline.sh` and `tests/herdr_live.sh`, then fix any regressions, for example tests that compared `line_for` text or the start's message or register.
- [ ] T025 Constitution checks (V, VII): `git grep -n -i "speckit\|claude" -- lua/` shows the start line only in `adapters/claude.lua`, plus the existing default mapping; `git grep -n "nvim_set_hl" -- lua/` shows only `ui.lua`, and every call there has `default = true`; and no style mark is computed from agent-text content (read `_render_view` and `build`).
- [ ] T026 Create `specs/008-ux-improvements/verification.md`: the requirement map (FR-001–FR-018 → U1–U5, Q-live-008, dogfooding), the suite runs with the commit, design notes (R2 question style, R4 readiness gate, R6 focus correction), and an empty dogfooding section.
- [ ] T027 Dogfooding with the maintainer on `~/Munka/sf-dogfood`, per [quickstart.md](quickstart.md#dogfooding-maintainer-with-claude-on-munkasf-dogfood). Point `~/.config/nvim/lua/plugins/specforge.lua` at this worktree and restart Neovim. Then:
  - T5: SC-001;
  - F3: SC-002, noting whether a folder-trust menu appeared and what happened;
  - `A` types nothing;
  - F1: SC-004, including `:colorscheme default`;
  - F2: SC-005.

  Record the findings in `verification.md`. Commit only when the maintainer asks. Then Review 1 and Review 2, at most.

## Dependencies

- Phase 1 → Phase 2 → every story.
- US1, US2, US3 and US4 are independent of each other after Phase 2. They share `dashboard.lua` `build()` and its `marks` plumbing, so run T008 (which adds `add(text, row, marks)`) before T017 and T020.
- T007 comes before T008. T009 comes before T010 and T011. T012 and T013 come before T014, which comes before T015. T018 comes before T019, which comes before T020.
- Polish comes after all the stories you want shipped. T027 is last.

## Parallel opportunities

- **US1:** T005 (tests) alongside T006 and T007 (the same file, so in sequence). T008 follows.
- **US2:** T009 (`tests/support.lua`), T012 (`adapters/claude.lua`) and T013 (`workspaces.lua`) at once. Then T014, T015, T010 and T011.
- **US4:** T018 (`herdr.lua`) alongside US3's T016.
- **Polish:** T022 and T023 at once.

## Implementation strategy

1. **MVP:** Phases 1–3 (US1). The maintainer's main complaint (T5) is fixed and can be dogfooded alone.
2. **Add US2 (F3):** the guided start without the paste step.
3. **Add US3 (F1), then US4 (F2):** smaller visual gains.
4. **Polish:** live check, suites, verification record, dogfooding, then two reviews at most.

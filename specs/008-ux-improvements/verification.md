# Verification: UX Improvements

## Implementer record (T024, T025)

**Tested state:** the implementation of T001–T026 on branch `008-ux-improvements`, on top of `9daf20b` (the 008 documents with the analysis fixes). Committed with this file, after the dogfooding changes below, on top of the merge with main (1a5288d).

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, Herdr 0.9.5 (protocol 22).

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/observer.lua` | 29 passed, 0 failed |
| `nvim --headless --clean -l tests/reader.lua` | 46 passed, 0 failed |
| `nvim --headless --clean -l tests/agents.lua` | 20 passed, 0 failed (U1, U2 new) |
| `nvim --headless --clean -l tests/workspaces.lua` | 16 passed, 0 failed (U4, U5 new) |
| `nvim --headless --clean -l tests/inbox.lua` | 11 passed, 0 failed (U3 new) |
| `nvim --headless --clean -l tests/waiting.lua` | 13 passed, 0 failed (U3's waiting-item checks added to W5) |
| `tests/offline.sh` | probe blocked; 29 + 46 + 20 + 16 + 11 + 13 passed |
| `tests/herdr_live.sh` | `Q-live-005 ok`, `Q-live-006 ok`, `Q-live-007 ok`, `Q-live-008 ok`, `herdr_live: ok (0.9.5)`, isolated `HOME` |

**Changed existing checks (SC-006):** only W11's expected message. A partial start with an agent now says why the line was copied: "Next step copied (the start did not finish): …". The listed items and the sent text are otherwise unchanged.

**Constitution checks (T025):**
- **Vendor names (VII):** `git grep -n -i "speckit\|claude" -- lua/` shows the start line in `adapters/claude.lua`, the existing default mapping `M.DEFAULT_ADAPTERS = { claude = 'claude' }`, the existing `provider.lua` preset, the existing copied-line default in `dashboard.lua` (used when a start has no agent or no template, as before 008), and the `start_line` documentation comment in `workspaces.lua`.
- **Highlights (FR-002):** `nvim_set_hl` appears only in `lua/specforge/ui.lua`. The linked styles use `default = true`. `SpecForgeQuestion` cannot be a link (it adds bold), so it is set without `default`, but only while the group is empty or still holds exactly what SpecForge last set (research R2). U1 checks that a developer's `:highlight` wins over `ui.setup()`.
- **Position only (FR-010):** `inbox._render_view` tags each line as it adds it (`tag()` right after `add()`), and `dashboard.build` passes marks with `add()`. No mark looks at the content of agent text. U3 shows a context line `Keys: x pretend` styled as agent text, not left plain like SpecForge's key line.

## Requirement map

| ID | Check |
| --- | --- |
| FR-001 | U1 (every name in `ui.STYLES` and `SpecForgeQuestion` defined); the names and defaults are documented at the top of `lua/specforge/ui.lua` and in [contracts/styles.md](contracts/styles.md) |
| FR-002 | U1 (an override survives `ui.setup()`; every style is defined again after `:colorscheme default`) |
| FR-003 | U1, U3 (the styled text is the existing word or mark; no text removed); dogfooding SC-004 with colours off |
| FR-004 | U1 (each state word), U3 (`!` and `?` marks in the inbox list, `!` in the dashboard section), W5 (`?` mark) |
| FR-005 | U1 (active id styled; a feature whose only agent ended is not) |
| FR-006 | U1 (artifact rows and the Constitution row dimmed; feature ids only on feature rows) |
| FR-007 | U3 (wrapped question lines are whole-line `SpecForgeQuestion`; choices and context are `SpecForgeAgentText`), W5 (a waiting item's question) |
| FR-008 | U3 (headings, `[j/k]` hint, `Choices`, `Keys:` and `Recent output` are plain), W5 (judge, rule, reason, facts and `Keys:` lines are plain) |
| FR-009 | U3 (the dashboard's Inbox line styles only the mark and the question excerpt, cut to the line) |
| FR-010 | U3 (agent text that looks like a key line is still agent text); T025 reading |
| FR-011 | U4 (the claude preset's line); U5 (a kind without a preset types nothing) |
| FR-012 | U5 (`start_line = ''` turns typing off; a control character is refused by `agent_config`) |
| FR-013 | U4 (exactly one `pane.send_input` without keys, to the agent pane; cursor on `g:<pane>`; message names `f`), U5 (`A` sends nothing) |
| FR-014 | U5 (no template, turned off, `blocked`, a failed send: the register holds the line, the message gives the reason, one send at most, no retry), W11 (a start that did not finish) |
| FR-015 | U4, U5 (the `start_line` step in the action log, `ok` or `skipped` with the reason); the step runs inside `run_co`, under the start's action token |
| FR-016 | U2 (same name: nothing; different: dimmed `· Herdr: <label>` before the source; cut to 40; sanitized) |
| FR-017 | All existing suites pass unchanged apart from W11's message |
| FR-018 | VISION.md updated with the spec (a0637a7); after merging main (1a5288d), 009 is Explain Highlighted Text and Evidence Hooks is 010 |
| SC-001, SC-002, SC-004, SC-005 | Dogfooding (T027) |
| SC-003 | U5 |
| SC-006 | The runs above |

## Design notes

- **R2, the question style:** `SpecForgeQuestion` is built from `Visual`'s background (else `CursorLine`'s) plus bold, and rebuilt on `ColorScheme` while it still holds SpecForge's own attributes. It is applied as `line_hl_group`, so a wrapped question reads as one band.
- **R4, the readiness gate:** the start line waits for `idle` or `done` with `launch_pending` false, polling every 500 ms for up to 30 s, and stops at once on `blocked` or a missing pane. The claude preset's `start_ready` then requires an empty prompt line under a rule or box border within the last 12 lines, no numbered option from the box down, and no menu that `read` understands. Two deviations from the task text, both on the safe side or needed for a fresh session:
  - Numbered lines above the input box do not block typing. A fresh Claude Code screen may show a numbered tips list above the box. A menu is still caught by `read()` and by the option check from the box down. The trust menu's `❯ 1. Yes` line also counts as a non-empty prompt line.
  - A dimmed suggestion of the form `Try "…"` on the prompt line counts as empty, because `strip_ansi` removes the dimming. **Check this in dogfooding:** if Claude Code shows another placeholder, the line is copied ("the agent is showing a prompt or its input is not empty") and not typed.
- **R6, focus:** SpecForge adds no Herdr focus change. After a typed start, the dashboard expands the new feature, so the agent row can be shown, and puts the cursor on `g:<pane>`. While that row is not listed yet, the cursor goes to the feature row and moves to the agent row when it appears.
- **Q-live-008:** the probe text stays on the isolated shell's prompt line. It is not cleared afterwards, because the isolated server is stopped at the end of the run.

## Dogfooding (T027, maintainer with Claude)

**Session 1 (2026-12-08), tokyonight (LazyVim default):**
- Dashboard colours read well: `idle` green, the active feature id bright, reference rows in the background.
- Change: the reference rows were italic and hard to read, because `SpecForgeDim` linked to tokyonight's italic `Comment`. `SpecForgeDim` now takes `Comment`'s colour without the italic (same rule as `SpecForgeQuestion`: set only while empty or still SpecForge's own). U1 checks it, and that an override wins.
- Addition: the maintainer asked where the colours are explained. The dashboard now has `?` (shown in the key line as `[?] colours`): a small window listing each style with a sample in it and its meaning. U1 checks every entry is listed and styled, and that `q` closes it.
- Runs after the change: agents 20, observer 29, inbox 11, waiting 13, workspaces 16, reader 54 passed.
- SC-002 (typed): on sf-dogfood, `n` → `start-line-check` → Start with agent created `003-start-line-check` (worktree, workspace, Claude Code v2.1.339). No folder-trust menu appeared. The input box showed `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/003-start-line-check ` and nothing was sent. Claude Code's empty input passed `start_ready`.
- Finding: `A` on `001-wait-a` (no workspace) seemed to do nothing. It asked "Start agent?", then refused with "press w first", but the dashboard's messages are at the bottom of the buffer, off-screen on a long list. Two changes, both from 005 behaviour:
  - Every dashboard message is also sent through `vim.notify` (title SpecForge; refused, failed and partial actions as warnings). The Messages section stays as the history.
  - `A` on a feature without a workspace says "<id> has no workspace yet: press w to open one, then A to start an agent in it." at once, with no dialog. It reads Git and Herdr fresh first, because the dashboard's copy can predate a workspace `n` just created (W6 caught that). W6 checks the message, the warning notification, no dialog and nothing sent.
  - Runs after the change: workspaces 16, observer 29 (US4's child session silences notifications so its output stays the counts), agents 20, inbox 11, waiting 13, reader 54 passed.
- After the restart: `A` on `001-wait-a` without a workspace showed the notification at once; after `w`, `A` started Claude with an empty input (SC-003 / FR-013: `A` types nothing). Confirmed by the maintainer.
- SC-001: the agent on `001-wait-a` asked a menu question (shown as blocked, `!`). The dashboard's Inbox line styled the `!` red and only the question excerpt in the band; the inbox showed the question in the bold band, the four choices as agent text, and `Choices` / `Keys:` plain. Confirmed by the maintainer.
- SC-004: `:colorscheme tokyonight-day` (light) and `:colorscheme default`: every style stayed visible and readable (in `default` the active feature id is bold, `done` green, reference rows grey); the words carry the meaning on their own. Confirmed by the maintainer.
- SC-005: `herdr workspace rename wP colour-test` (run by the maintainer). The agent row under the worktree's 001-wait-a read `Agent claude (pane wP:p2)  idle  · Herdr: colour-test  [label]`, the suffix dimmed; the agent stayed placed by its `specforge_feature` token. The rename showed without pressing `r`. Confirmed by the maintainer.
- Observation for the Project Tree candidate (VISION.md): the maintainer first looked at the main checkout's copy of 001-wait-a, which has no agent; the agent is listed only under the worktree's entry further down.

**Result:** SC-001 to SC-005 confirmed in dogfooding, with three changes made along the way (Dim not italic, the `?` legend, messages as notifications and `A`'s early workspace check).

**After the dogfooding checks: "label" wording.** The maintainer asked what "label" means: the dashboard used it for SpecForge's hidden workspace token (`specforge_feature`), while Herdr calls its workspace name `label`, and the agent row ended in a bare `[label]`. Shown text only (internal names, step ids and Herdr requests unchanged):
- SpecForge's token is the **feature tag**: "Workspace missing: worktree, workspace, feature tag, registered", step reports ("FAILED feature tag", "feature tag removed"), the open and close dialogs (`Keep tag` / `Replace tag`, "Remove tag, type:"), and placement reasons ("feature tag \"999\" names no feature", "no feature tag, …").
- Agent rows say how they were placed: `[by tag]`, `[by branch]`, `[by current feature]`.
- The `?` legend explains those three and `Herdr: <name>`.
- Tests: only expected strings changed (agents, workspaces). All suites pass: agents 20, workspaces 16, inbox 11, waiting 13, observer 29, reader 54.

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

## Independent Review 1

**Reviewer:** an independent agent. It had no access to the implementer's reasoning and judged only against the 008 documents and the constitution. It ran headless with HOME and XDG folders isolated in a session scratch folder, used only the fake Herdr, had no network access, never ran the `herdr` CLI and never connected to a real Herdr socket. The repository was left unchanged. Four probes: multibyte columns, focus and highlight attributes; `start_ready` screens; FR-016 with a long feature name.

**State reviewed:** `bffafb2`. Runners, 2026-12-08: observer 29, reader 54, agents 20, workspaces 16, inbox 11, waiting 13 passed; `tests/offline.sh` deny profile active, all passed. `tests/herdr_live.sh` was not run: its cleanup calls `herdr server stop`, and the reviewer could not confirm that it reaches only the isolated socket. The reviewer read Q-live-008 and relied on the recorded `Q-live-008 ok`.

**Requirements:** FR-001 to FR-007, FR-009 to FR-015, FR-017, FR-018, SC-003 and SC-006 met. FR-008 and FR-016 are partly met (S2, S1). SC-001, SC-002, SC-004 and SC-005 are met by the dogfooding record.

**Checked and holding:** the readiness gate (states that keep polling, states that skip at once, timeout after each poll, one `start_ready`, a read error counts as no); a single send with no keys under the live token, nothing sent when an earlier step fails, no `start_line` step in `A`; `claude.start_ready` true and false screens (boxed and ruled input, no-break space, tips list, `Try "…"`; typed text, `> 1. do this`, unboxed trust menu, shell prompt, empty screen); exact extmark columns with `▸ ▾ · … é`; a label equal to the feature after sanitizing adds nothing; position-only marks; `A`'s fresh early check; `validate_snapshot` with a missing or null label; vendor names only in the adapter (and L4).

**Blockers:** none.

**Should-fix:**
- **S1. Feature names over 40 characters always get a "Herdr:" suffix.** `agents.lua` stores the label already cut to 40, and `dashboard.lua` compares the cut text with the feature. A 45-character feature with an identical label shows `· Herdr: 011-describe-highlighted-text-in-the-ed…`. Fix: compare the sanitized, uncut label; cut only for display.
- **S2. SpecForge's own placeholders use the question style.** The inbox notice "question not read — press f to see the pane" is tagged `SpecForgeQuestion`, and on the dashboard `line_for` returns a question range for `(reading…)`, `(question not read)` and `(question could not be read)`. FR-008 says notices use neither style. Fix: no tag on the notice; `line_for` returns no range for placeholders.
- **S3. The cursor can stay pinned to the feature row.** After a typed start, while the agent row is not listed, every render moves the cursor to the feature row, until the agent row appears. If it never appears (feature collapsed, pane closed, Herdr uncertain), the developer's cursor keeps being pulled back. Fix: use the fallback once, then clear it.

**Limitations:**
- **L1.** A `pane.send_input` with no reply is reported as copied, though the line may already be typed; pasting would duplicate it. The message could say "may already be typed".
- **L2.** The readiness wait holds the action token up to about 30 s, so inbox answers are refused with "another action is running" meanwhile (by contract).
- **L3.** `start_ready` is a heuristic (`Try "…"` counts as empty), with a small race if the developer types between the read and the send.
- **L4.** The copied fallback `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> ` for an agent with no template is Spec Kit / Claude syntax in the core. It comes from 005 and the spec keeps "today's behaviour", but it sits in tension with FR-011.
- **L5.** A very slow start (all steps plus the 30 s wait) could approach `herdr.ACTION_MAX_MS` (120 s); past it, the start's last request would fail as an internal step.

**Notes:**
- **N1.** `SpecForgeQuestion` copies only the GUI background, so with `notermguicolors` it is bold with no band. Copy `ctermbg` too.
- **N2.** Dashboard notifications print to stderr in the headless suites (harmless; the observer suite silences them).
- **N3.** A start without an agent still says "Next step copied: …" with no reason, as scenario 2 asks.
- **N4.** When a dashboard Inbox line is cut inside the excerpt, the `…` is drawn in the question band too.

**Fixes after Review 1** (2026-12-08, at the maintainer's go-ahead: S1, S2, S3, N1 and L1 fixed; L2–L5 and N2–N4 accepted as recorded):
- **S1:** `agents.build` keeps the sanitized Herdr name whole; the dashboard compares it whole with the feature and cuts it to 40 only for display. U2: a 45-character feature with the same name adds nothing.
- **S2:** `inbox.question_start` also says whether its text is the agent's; `line_for` gives no question range for SpecForge's placeholders (`(reading…)`, `(question not read)`, `(question could not be read)`), and the inbox's "question not read — press f to see the pane" notice is no longer tagged. An agent-reported blocked label is still styled. U3 checks both.
- **S3:** the feature-row fallback after a typed start moves the cursor once and is then cleared; only the agent row can still move it. U2 checks that a later render keeps the developer's cursor.
- **N1:** `SpecForgeQuestion` takes `ctermbg` as well as `bg` (from `Visual`, else `CursorLine`). U1 checks both.
- **L1:** a start-line send with no reply now says "no reply from Herdr; the line may already be in the agent's input, check before pasting".
- Runs: `tests/offline.sh` deny profile active; observer 29, reader 54, agents 20, workspaces 16, inbox 11, waiting 13 passed.

## Independent Review 2

**Reviewer:** an independent agent, doing a confirmation-only review (constitution VI): it checked only the Review 1 fixes (`ea67951..09e9517`) and every caller they touch. It ran headless with HOME and XDG folders isolated in a session scratch folder, used only the fake Herdr, had no network access, never ran the `herdr` CLI or `tests/herdr_live.sh`, and left the repository unchanged. One probe: a scratch copy of the workspaces suite with a `pane.send_input` that reaches the fake and then reports `transport`.

**State reviewed:** `09e9517`, clean tree. `tests/offline.sh` deny profile active: observer 29, reader 54, agents 20, workspaces 16, inbox 11, waiting 13 passed. The L1 probe: 13 cases passed.

**Fixes:**
- **S1 confirmed.** The whole sanitized name is compared; it is cut to 40 only for display; `workspace_label` has no other reader. A different name is still cut and sanitized.
- **S2 confirmed.** `question_start` marks the three placeholders as not the agent's; `line_for` (one caller, the dashboard) gives them no range; in the inbox view `SpecForgeQuestion` is applied only in `add_question`, which receives agent text only.
- **S3 confirmed.** The fallback is cleared after its first use; later renders keep the developer's row; the agent row can still take the cursor.
- **N1 confirmed.** `bg` and `ctermbg` are each taken from `Visual`, else `CursorLine`; the FR-002 rule compares the whole definition, so SpecForge's own band is rebuilt and anyone else's is kept.
- **L1 confirmed.** A `transport` error gives copied with "no reply from Herdr; the line may already be in the agent's input, check before pasting"; exactly one send, no retry; other errors unchanged.

**New findings:** none that block. Notes:
- **N5.** The dashboard message cuts the reason to 80 characters, so the L1 text ends "check before…"; the action log keeps it whole.
- **N6.** The whole name is still capped at 80 by `sanitize`'s default, so a feature name over 80 characters with an identical Herdr name would get a suffix. Names SpecForge creates are at most 56 characters.
- **N7.** If the agent row never appears, `focus_id` stays set and could move the cursor when that row appears much later (for example after expanding the feature); the next action overwrites it.

**Verdict:** accept.

## Maintainer decision

**Accepted** by the maintainer on 2026-12-08, after dogfooding (T027), Review 1 and Review 2. The final tested state is the commit that records this decision. These limitations and notes are approved:
- **Review 1 L2:** the readiness wait holds the action token up to about 30 s, so inbox answers are refused meanwhile (by contract).
- **Review 1 L3:** `start_ready` is a heuristic (`Try "…"` counts as empty), with a small race if the developer types between the read and the send.
- **Review 1 L4:** the copied fallback for an agent without a template is Spec Kit / Claude syntax in the core (from 005). Follow-up: copy only a configured or preset template.
- **Review 1 L5:** a very slow start could approach the 120 s action limit.
- **Review 1 N2–N4, Review 2 N5–N7:** notification text in headless test output; no reason in "Next step copied" without an agent; `…` drawn in the band when an Inbox line is cut; the reason cut to 80 characters in the dashboard message; names over 80 characters compared cut; a pending agent-row focus that can apply late.

VISION.md now lists 008 as done, and the Project Tree candidate (worktrees under their project, agent roll-up counts) is recorded for ordering. No third review. The branch is merged into `main`.

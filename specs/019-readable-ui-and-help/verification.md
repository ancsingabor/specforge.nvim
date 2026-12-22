# Verification: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [Tasks](tasks.md) · [Validation guide](quickstart.md)

**Status:** implemented, with the dogfooding fixes; D1 and D3 passed; D2, D4, D5 and D7 pending; Review 1 running (D6 is part of it); Review 2 pending.

## Automated checks (2026-12-21, working tree on top of 344dd66)

- `nvim --headless --clean -l tests/readable.lua`: U1–U20, U8b (scroll kept on redraw), U21 (unlisted turns audited), U18b (late registration) and the build-time check pass (24/24).
- `SPECFORGE_RUNS=10` for U17–U20 (each run starts a second Neovim, `tests/fixtures/judge_holder.lua`, on the same isolated state folder and fake Herdr): 10 of 10 for each case (SC-006, SC-007).
- Build time (T064): `dashboard` `build()` with 11 registered projects and 30 features, median of 5 runs, about 1.6 ms (the limit is 50 ms; the goal 20 ms).
- `sh tests/offline.sh`: every offline suite passes, network denied (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 25, readable 24; release.sh), exit 0.
- `sh tests/herdr_live.sh` against an isolated Herdr 0.9.5: every Q-live check passes (005, 006, 007, 008, 012, 014, 015, 016, 017, **019**, Q4), exit 0. Q-live-019 printed the fields of a tab: `agent_status, focused, label, number, pane_count, tab_id, workspace_id`. A new tab's label is its number; `herdr tab rename` changes the label and keeps the number (FR-016: tab names renamed by hand do reach SpecForge).

### Changes to existing tests

Assertions on the old wording were updated, none removed (FR-032):

- `tests/agents.lua`, `tests/workspaces.lua`: agent rows read `<name> · tab <n> · <state>` (no `Agent …`, no `(pane …)`); a Herdr-app agent reads `<name> · <state> · app`. Rows are found by pane ID through `S.rows` (`shows_pane`, `agent_line` in `tests/support.lua`). `missing: … ([w] workspace)`, `workspace: not observed …`. The hint lines are read wherever they wrap. P3 and U2 leave out the marks of the project name and the agent name and tab. U1 reads the legend from the help page (`?`). Artifact rows are `SpecForgePhaseFile` (the constitution stays `SpecForgeDim`).
- `tests/inbox.lua`, `tests/waiting.lua`: `[key] word` key lines, `──── Agent output (not stored) ─`, the judge block read with its lines joined, `S1 built-in`, `question not read · [f] pane`, A2 checks `turn` and then leaves it out.
- `tests/reader.lua`: the key hint `[K] explain  [gK] explain again  [gs] file brief  [gS] new brief`; outdated lines end in `· [gS] new brief` / `· [gK] explain again`.
- `tests/usage.lua` V11: `[r] refresh  [C] clear  [q] close`; each period is a part under its separator.
- `tests/start_any.lua` T1: `proj-002  not registered · 1 feature · [a] add  [D] register all`.
- `tests/judge_rules.lua` J11, J13: `[t] reply  [m] rule` and `S1 built-in`.
- `tests/herdr_live.lua` Q-live-012: the app agent's row grammar.

### Deviations from tasks.md

- Widths: headless Neovim has no UI and keeps an 80-column screen, so the cases render at 80, 60 and 40 (not 120), with a filler window beside the view for the narrower widths. U8 shrinks the inbox window to 50 and fires `WinResized` itself (headless Neovim does not redraw, so it fires none).
- U7: the judge contract stores at most `policy.MAX_REASON` (200) characters of a reason; the case checks that the stored reason is shown whole, wrapped with the hanging indent, rather than all 300 characters.
- U15 checks `audit.row_text` on hand-made entries rather than through recorded flows.
- U18: the second Neovim's question is one the codex adapter does not read (`Tell me whether to go on.`), so only its judge finds it. U18b checks late registration: the turn is decided there while this Neovim does not know the project yet, and is listed after `r`. U19 answers with `y` in the follower only (answering in the holder is the existing path, covered by `waiting` and `judge_rules`).
- T031: the 3 s timer runs while the dashboard is open, not only while a holder elsewhere is named. It also starts the `judge/` folder watch once that folder exists: opening the dashboard writes nothing (A10 checks that the state folder is untouched), so the folder is made by the first judge lock.
- A Herdr-app agent's row has no tab (`<name> · <state> · app`): it has no Herdr TUI tab, and `tab ?` would mislead.
- The `question not read` line reads `question not read · [f] pane`, as a key hint (FR-015).

## Requirements

| Requirement | Checked by |
| --- | --- |
| FR-001, FR-002 | U1, U2, U3, U4, U8 |
| FR-003, FR-004, FR-005 | U5 |
| FR-006, FR-007, FR-009 | U13 |
| FR-008 | U14 |
| FR-010, FR-012, FR-013 | U9 |
| FR-011, FR-029 | U11 |
| FR-014 | U10, U16 |
| FR-015 | U6, U4 (`ui.keys`) |
| FR-016 | Q-live-019 |
| FR-017, FR-018 | U7, U4 (`ui.wrap`) |
| FR-019, FR-020 | U15 |
| FR-021, FR-022 | U17 |
| FR-023, FR-025 | U18, U18b |
| FR-024 | U19, U20 |
| FR-026 | every case runs in the isolated state folder; A10 (agents) |
| FR-027, FR-028 | U15, U16 |
| FR-030 | U12 |
| FR-031 | U5, U7 |
| FR-032 | the suites above, updated, none deleted |
| SC-001 | U1–U3 |
| SC-002 | U6 |
| SC-003 | U5 |
| SC-004 | U7 |
| SC-005 | U15 |
| SC-006 | U17 (10 of 10) |
| SC-007 | U18, U19 (10 of 10) |
| SC-008 | U13; dogfooding D6 |
| SC-009 | U9, U10 |
| SC-010 | `tests/offline.sh`, `tests/herdr_live.sh` |
| SC-011 | dogfooding D7 |

## Dogfooding (maintainer)

| Step | What | Result |
| --- | --- | --- |
| D1 | SpecForge and Herdr side by side on the real setup. Preset values today (`ui.TOKENS.dark`): text `#cdd6f4`, subtext0 `#a6adc8`, overlay0 `#6c7086`, surface0 `#313244`, blue `#89b4fa`, mauve `#cba6f7`, teal `#94e2d5`, green `#a6e3a1`, yellow `#f9e2af`, peach `#fab387`, red `#f38ba8`. Record the agreed values. | passed (maintainer, 2026-12-21: the preset values kept as they are) |
| D2 | Rename a tab by hand in the Herdr TUI. | pending |
| D3 | A real `/speckit-clarify` turn in the inbox. | passed (maintainer, 2026-12-21, with a real Claude turn; it found the two dogfooding fixes below) |
| D4 | Two SpecForge tabs, judge on for one project; a turn only the judge finds. | pending |
| D5 | A narrow window (40 columns) and the LazyVim setup. | pending |
| D6 | Review 1's verifier: only the `?` page, isolated Herdr, synthetic project. | pending |
| D7 | The maintainer's verdict. | pending |

## Best effort

Tab names renamed by hand (spec Assumptions): Q-live-019 shows that Herdr 0.9.5 reports a rename in the snapshot's `tabs[].label`, so rows show `tab 2 "stats impl"`. A Herdr that stops reporting it would leave the position alone (`tab 2`).

## Review 1

## Review 2

## Dogfooding fixes

- 2026-12-21: the inbox jumped back to the selected item on every redraw (agent polls, judge timer), so the taller question band could not be scrolled. A redraw now keeps the view; `j`/`k` and reopening still place the cursor on the item (U8b).
- 2026-12-21: a turn the AI judge read but did not list (it answered "not waiting", or it failed while the adapter read no question) left no trace, so a missing inbox item could not be traced. Such a turn now writes a `decision` record with outcome `not_waiting` (code `judge_not_waiting`) or `failed` (the error's code) and the judge's reason. The audit view shows `not listed: …` with the reason, wrapped, on the line below. After a restart the turn counts as decided: it is not judged again and stays hidden. A follower ends its follow on such a record. A re-judge after a rules change that answers "not waiting" still keeps the item and its earlier decision, and writes nothing. `tests/waiting.lua` W5 now counts only the listed items' decision records (U21).

# Verification: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [Tasks](tasks.md) · [Validation guide](quickstart.md)

**Status:** implemented (`76cfa05`), with the dogfooding fixes; dogfooding D1–D6 passed (D5 with a note). Review 1 (2026-12-22): accept with fixes; its findings fixed (`9dd11ca`). Review 2, the last one (constitution VI): accept with fixes; its three findings and D5's fix in `03394be`. **Accepted by the maintainer on 2026-12-22**, with the known limits below, and merged into `main`.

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
| D2 | Rename a tab by hand in the Herdr TUI. | passed (maintainer, 2026-12-22: `Ctrl+b`, `Shift+T`; the row read `claude · tab 2 "Lovely Tab" · idle` within seconds) |
| D3 | A real `/speckit-clarify` turn in the inbox. | passed (maintainer, 2026-12-21, with a real Claude turn; it found the two dogfooding fixes below) |
| D4 | Two SpecForge tabs, judge on for one project; a turn only the judge finds. | passed (maintainer, 2026-12-22: a second SpecForge started with `nvim -c SpecForge` in a new tab read `judge: in the specforge tab (show for specforge)`) |
| D5 | A narrow window (40 columns) and the LazyVim setup. | passed with a note (maintainer, 2026-12-22, a Neovim narrowed to about 45 columns, LazyVim): key hints, separators, the band, choices and the help page fit; the blocked item's `Question (reported by …)` line was cut and is fixed (dogfooding fixes below); the dashboard's header and project rows still run past the edge (known limit) |
| D6 | Review 1's verifier: only the `?` page, isolated Herdr, synthetic project. | failed at step 2 (Review 1 B2) |
| D7 | The maintainer's verdict. | accepted (maintainer, 2026-12-22) |

## Best effort

Tab names renamed by hand (spec Assumptions): Q-live-019 shows that Herdr 0.9.5 reports a rename in the snapshot's `tabs[].label`, so rows show `tab 2 "stats impl"`. A Herdr that stops reporting it would leave the position alone (`tab 2`).

## Review 1

### Review 1 (2026-12-22, independent agent): accept with fixes

Tested commit `76cfa05` (tree clean before and after). Suites run by the reviewer: `sh tests/offline.sh` exit 0 (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 25, readable 24; release.sh ok); `sh tests/herdr_live.sh` exit 0 on an isolated Herdr 0.9.5 (Q-live 005, 006, 007, 008, 012, 014, 015, 016, 017, 019, Q4). Judge sharing, the holder file (0600 in a 0700 folder), the header, the band, separators, wrapping and the presets work as claimed. No safety or privacy problem (constitution III–V).

Weak or missing coverage: FR-013 (U9's ID check could not fail), FR-015/SC-002 (hints inside sentences not checked), FR-019/FR-020/SC-005 (U15 never read the rendered audit view), SC-008 (D6 stuck), FR-021 holder form untested (reviewer probe P9 passes), FR-014 send-now and overlap prompts are `vim.ui.select` (N1), U21's restart part never restarts (L2), FR-023 needs the question on screen word for word (L1), SC-004 checks 200 stored characters (documented deviation).

D6 (SC-008): on an isolated Herdr with a synthetic project and no `vim.g.specforge`, a new user following only `?` registered the project but got stuck at step 2: "Start with agent" is only offered when `agent.kind` is set, and neither the page nor the README says so (B2). With a kind set, the start worked.

| ID | Class | Finding | Evidence | Decision and fix |
| --- | --- | --- | --- | --- |
| B1 | Blocker | Audit rows are cut at the window width; the outcome (FR-019) and the rule (FR-020) sit at the end of a ~176-column row, so neither shows at 80 columns. | P1, P1b; `audit.lua:652` | Fixed. A row too wide for the window splits in two (`audit.row_lines`): the time, outcome and rule first (with the place too when it fits), then the place and the quoted question and reply, indented. At 80 and 60 columns the outcome and rule show whole; at 40 the outcome is cut after about 20 characters (the time takes 18). U15 checks it at 80, 60 and 40. |
| B2 | Blocker | Quick start step 2 cannot be done with the default config: "Start with agent" needs `agent.kind`, which the page and README do not mention. | D6 run 1; `ui.lua:697`, `README.md:62`, `dashboard.lua:2473` | Fixed. Quick start step 2 (help page and README, same words) says the choice shows once `vim.g.specforge` names the agent: `agent = { kind = 'claude' }`. Step 1 now says `[a]`/`[d]`, then type the folder (N2). U14. |
| B3 | Blocker | The worktree row shows the raw Herdr workspace ID (`Workspace w2 "001-second"`), unstyled, old wording (FR-013); U9's check is vacuous. | D6 run 3, P10; `dashboard.lua:794`, `tests/readable.lua:749` | Fixed. The worktree row says `workspace "<label>"` in `SpecForgeWorkspace`, never the ID. U9 now checks the fixture's real IDs (`w<n>`, `w<n>:p<n>`) and the worktree row. |
| B4 | Blocker | Hints inside sentences still use `press x` (dashboard empty state, unregistered folder, dimmed row, inbox Blocked part, empty vocabulary) (FR-015, SC-002). | D6 dump; `dashboard.lua:899,949,2009`, `inbox.lua:52`, `vocabulary.lua:74` | Fixed. Every hint inside a sentence uses the shared helper (`ui.with_keys`, `ui.hint_text`) and is marked; messages mark only their trailing run of `[key] word` (`ui.trailing_key_marks`), so agent text is never marked. Converted: the empty dashboard, the unregistered folder, the dimmed-row message, the started message, the inbox's unread question, its notices (`· [t] reply`, `· [f] pane`), the empty vocabulary, the start messages (`[A] agent`, `[w] workspace`) and the audit view's `m` notice. U6 now fails on any `press x` in SpecForge's lines and checks that a hint in a sentence is marked; it covers the dimmed-row message and the empty vocabulary. |
| L1 | Limitation | A holder decision with `question_found = false` stores `question = ""`; a follower never lists it. | P5a; `inbox.lua` `check_follow` | Fixed. A follower lists a holder decision with `question_not_found` as `question not read · [f] pane`, like the holder. U18c. |
| L2 | Limitation | A turn the judge failed on (and the adapter did not read) is recorded as decided and never judged again, even after a restart. | P8; `policy.record_unlisted` | Fixed. A `failed` record does not decide the turn: after a restart it is judged again, and a follower keeps waiting. Only `not_waiting` counts as decided. U21 now restarts for real and checks both. |
| L3 | Limitation | At 40 columns a one-word separator title over ~33 characters is cut mid-word. | P3; `ui.lua:343-351` | Recorded as a known limit. |
| L4 | Limitation | Inbox status lines (`Waiting for a reply · read by: …`, `N earlier lines …`) are cut, not wrapped, below ~60 columns. | P11 | Fixed. `Waiting for a reply · read by: …` and `… N earlier lines …` wrap and are never cut. U18c checks the shared item at 40 columns. |
| L5 | Limitation | Under `herdr`, a later `background` or `termguicolors` change without a ColorScheme event keeps the old tokens. | P7 | Recorded as a known limit. |
| N1 | Note | FR-014: send-now and overlap prompts are `vim.ui.select`, which SpecForge cannot style. | `inbox.lua:2393`, `rules.lua:722` | Recorded: the send-now step and the overlap warning are `vim.ui.select` prompts; FR-014 styling does not reach them. |
| N2 | Note | Help wording: "`a` on its folder" (it asks for a path); `[]]] next part` hard to read; duplicates between Colours and Words; `SpecForgeHelpBorder` has no legend row. | P4 | Partly fixed: step 1 wording; the colourless rows left the Colours part (they stay under Words); `SpecForgeHelpBorder` has a Colours row. The `[]]] next part` hint is kept: it is the shared `[key] word` format with the real keys. |
| N3 | Note | README: a hand-set group survives `:colorscheme` only when set in a ColorScheme autocmd. | P7 | Fixed: the README says to set a hand-made group in a `ColorScheme` autocmd. |
| N4 | Note | Follows read the whole audit file every 3 s and on each change (~50 ms on 12 MB). | P12 | Recorded as a known limit (a later step may cache by file size and time). |
| N5 | Note | `m` on a shared item in a non-holder tab reaches 018's two-Neovim hold limit more easily. | 018 Review 1 L1 | Recorded as a known limit (018's two-Neovim hold). |
| N6 | Note | `tests/fixtures/judge_holder.lua` never checks its parent is alive; five orphans from 2026-12-21 were left running. | `ps` | Fixed: the orphans were stopped, and `tests/fixtures/judge_holder.lua` exits once the test's PID (`SF_PARENT`) is gone or its command folder is removed. |

Probes: `/private/tmp/claude-501/s/873731191983/scratchpad/review1/`.

After the Review 1 fixes (2026-12-22): `sh tests/offline.sh` exit 0 (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 25, readable 25; release.sh ok); `SPECFORGE_RUNS=5` of `tests/readable.lua` 25/25; `sh tests/herdr_live.sh` ok (0.9.5). Updated assertions (wording only, none removed): P6 (`workspaces`), I2 and I6 (`inbox`), W1 and W5 (`waiting`), T2, T8 and T11 (`start_any`), the started message (`workspaces`) and the not-confirmed notices (`inbox`, `waiting`).

### Known limits (approved by the maintainer on 2026-12-22)

- At 40 columns an audit row's outcome is cut after about 20 characters (B1).
- A one-word separator title over about 33 characters is cut mid-word at 40 columns (L3).
- Under the `herdr` preset a later `background` or `termguicolors` change without a ColorScheme event keeps the old colours (L5).
- The send-now step and the overlap warning are `vim.ui.select` prompts, which SpecForge cannot style (N1).
- A follow reads the whole audit file every 3 s and on each change (N4).
- `m` on a shared item in a tab without the judge reaches 018's two-Neovim hold limit more easily (N5).
- At narrow widths the dashboard's header lines and project rows run past the window edge without `…`; they behaved the same before 019, which made only separators, hints, the band and the judge text follow the width (D5). Follow-up: fit or wrap every dashboard row.

## Review 2

### Review 2 (2026-12-22, independent agent, the last one): accept with fixes

Tested commit `9dd11ca` (tree clean before and after). Suites: `sh tests/offline.sh` exit 0 (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 25, readable 25; release.sh ok); `sh tests/herdr_live.sh` exit 0 on an isolated Herdr 0.9.5; `SPECFORGE_RUNS=3` of `tests/readable.lua` 25/25. The reviewer ran the 9dd11ca tests against the 76cfa05 code: U15 (B1), U9 (B3) and U6 (B4) fail there; U14 (B2) passed there (R2-1). The L1, L2, L4, N2, N3 and N6 fixes are as described (U18c, U21 with a real restart). Changed older assertions (P6, U4, I2, I5, I6, W1, W4, W5, T2, T8, T11) are wording only; none removed.

| ID | Class | Finding | Decision and fix |
| --- | --- | --- | --- |
| R2-1 | Blocker (Review 2 rule) | B2 had no regression test: U14 only compared the README with `QUICK_START`, so it passed on 76cfa05. | Fixed: U14 checks that step 2 names `vim.g.specforge` and `agent = { kind = '…' }` (and the README matches it). |
| R2-2 | Limitation (caused by B1) | Rule rows were no longer cut at the window width (`row_lines` returned them whole). | Fixed: a rule row is cut with `…` as before. U15 checks it at 80, 60 and 40. |
| R2-3 | Note (caused by L2) | The dogfooding fixes entry still said a `failed` turn counts as decided after a restart. | Fixed: only `not_waiting` counts as decided; a `failed` turn is judged again. |

After the Review 2 fixes (2026-12-22): `sh tests/offline.sh` exit 0 (readable 25/25, every suite passing). There is no third review (constitution VI); the decision is the maintainer's.

## Dogfooding fixes

- 2026-12-21: the inbox jumped back to the selected item on every redraw (agent polls, judge timer), so the taller question band could not be scrolled. A redraw now keeps the view; `j`/`k` and reopening still place the cursor on the item (U8b).
- 2026-12-21: a turn the AI judge read but did not list (it answered "not waiting", or it failed while the adapter read no question) left no trace, so a missing inbox item could not be traced. Such a turn now writes a `decision` record with outcome `not_waiting` (code `judge_not_waiting`) or `failed` (the error's code) and the judge's reason. The audit view shows `not listed: …` with the reason, wrapped, on the line below. After a restart a `not_waiting` turn counts as decided: it is not judged again and stays hidden (a `failed` one is judged again, Review 1 L2). A follower ends its follow on such a record. A re-judge after a rules change that answers "not waiting" still keeps the item and its earlier decision, and writes nothing. `tests/waiting.lua` W5 now counts only the listed items' decision records (U21).
- 2026-12-22 (D5): the blocked item's `Question (reported by the agent, adapter: …)` line was cut at narrow widths; it now wraps like the waiting item's status line (Review 1 L4). U2 checks it at 40 columns.

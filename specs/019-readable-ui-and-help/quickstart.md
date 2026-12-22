# Validation Guide: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [UX design](design.md) · [UI contract](contracts/ui.md) · [Judge sharing contract](contracts/judge-sharing.md) · [Data model](data-model.md)

## Prerequisites

- Neovim 0.10+ (developed on 0.12.2), Git, macOS or Linux. Herdr 0.9.5 for the live check.
- Never use the maintainer's own state or Herdr session. The suites set every `XDG_*` folder and `HERDR_SOCKET_PATH` to temporary paths.

## Run

```sh
nvim --headless --clean -l tests/readable.lua   # U1–U20
tests/offline.sh                                # every offline suite, now including readable
tests/herdr_live.sh                             # adds Q-live-019
```

## Offline cases (`tests/readable.lua`)

Fixture: an isolated state folder. Two registered scratch Spec Kit repositories, `proj` (judge `show`) and `proj2` (judge `auto`), each with features in several phases, and an unregistered worktree of `proj`. The fake Herdr server of the `waiting` suite, whose snapshot has a workspace with two tabs (tab 2 labelled `stats impl`, one with two panes). Screens shaped like Claude Code's, including a 003-like clarify turn (a heading, an options table, a recommendation and an instruction line). The fake judge `tests/fixtures/fake_judge.lua`. Each case renders at widths 120, 60 and 40 unless stated, and reads lines and extmarks.

| Case | Steps | Expected | Covers |
| --- | --- | --- | --- |
| U1 | Open the dashboard with inbox items, projects and messages. | Separators `Inbox (n)`, `Projects`, `Messages` in that order, each with one empty line before and after; title marked `SpecForgeSection`, rule `SpecForgeRule`; each line ≤ width. | FR-001, FR-002, SC-001 |
| U2 | Open the inbox on the clarify item, then on a blocked 006 prompt. | Parts `Question`/`Blocked`, `Judge`, `Agent output (not stored)` separated as in U1; one key line after the judge block. | FR-001, SC-001 |
| U3 | Open audit, rules, usage and help. | Their separators as in [ui.md](contracts/ui.md); none at the top of a view has an empty line above it. | FR-001, SC-001 |
| U4 | Separator at widths 40, 14, 10 with a long title. | 40: whole title; 14: title cut at a word with `…`; 10: rule only. | FR-002 |
| U5 | The clarify item. | Every line of the agent's last message (heading, table rows, recommendation, instruction) has `SpecForgeQuestion` (line highlight) and the `▌` virtual text; none has `SpecForgeAgentText`; lines before the message are agent output. A 50-line message: the last 40 are banded and one line says `… 10 earlier lines …`. | FR-003, FR-004, FR-005, SC-003 |
| U6 | Render every view and the help page; scan all lines. | Every key hint matches `%[[^%]]+%] %S`; no `Keys:`; each action word equals `ui.ACTIONS`; `[x]` marked `SpecForgeKey`, the word `SpecForgeKeyAction`. | FR-015, SC-002 |
| U7 | A judge decision with a 300-character reason, kind and facts, at widths 60 and 40. | The joined words of each equal the input; continuation lines start with the hanging indent; no line ends in `…`; `│` virtual text on each judge line in `SpecForgeJudge`. | FR-017, FR-018, FR-031, SC-004 |
| U8 | Resize the inbox window from 120 to 50. | Rendered again within 100 ms; separators and wrapping fit 50. | FR-002, FR-017 |
| U9 | Expand `proj` and a feature with a workspace and two agents (tab 2 renamed, a split tab). | Rows read `workspace "<label>" · …`, `claude · tab 2 "stats impl" · working  [by tag]`, `… · tab 1 · 2 panes · idle`; no `w1H` or `:p2` anywhere; each row kind marked with its group. | FR-010, FR-012, FR-013, SC-009 |
| U10 | The 016–018 lines: a stale feature, a dimmed worktree, an unknown-project item, task facts, `S1 (built-in)`, the overlap warning text, the send-now prompt text. | Each carries its group (`SpecForgeStale`, `SpecForgeUnregistered`, `SpecForgeJudge`/`SpecForgeJudgeLabel`, `SpecForgeBuiltin`, `SpecForgeWarn`); the dialogs' words are unchanged. | FR-014, SC-009 |
| U11 | Define `SpecForgeTab` and `SpecForgeKey` by hand, then `:colorscheme default`; then `preset = 'colorscheme'`; then `notermguicolors`. | Hand definitions kept; with the `colorscheme` preset every new group is a link; with `notermguicolors` the `herdr` preset falls back to links; every group visible (has fg, bg or a link). | FR-011, FR-029 |
| U12 | Agent text containing `──── X ────`, `[t] reply` and `▌`. | No separator, key or band mark is placed on it. | FR-030 |
| U13 | `?` on the dashboard. | A float titled ` SpecForge help `; cursor on line 1; the first part is `Quick start` with the four steps; then `Keys`, `Colours`, `Words`; `]]`/`[[` move between separators; `q`, `?`, `Esc` close. | FR-006, FR-007, FR-009, SC-008 |
| U14 | Compare the help page with README.md. | The README's Quick start equals the page's four steps; every key in each view's hint list appears in the README's key table and the page. | FR-008 |
| U15 | Audit with a developer reply, a show-mode decision, an auto reply with S1 and one with P1, confirmed and not confirmed. | Question `SpecForgeQuestion`, reply `SpecForgeReply`, `auto`/`judge` `SpecForgeJudge`, outcomes `SpecForgeOk`/`SpecForgeWarn`; judge rows end with `S1 built-in` / `P1`. | FR-019, FR-020, FR-028, SC-005 |
| U16 | Rules view with S1, S2 and P1; an inbox judge line and the dashboard's "Judge replied" naming S1. | `Built-in` (S1 with `built-in` tag) first, then `All projects`, then `proj`; the tag in all three places. | FR-027, FR-028 |
| U17 | Two Neovims (the second via `vim.system`) on one state folder; the first takes `proj`'s lock, then `proj2`'s is untaken. | First: `judge: here (show for proj) · not started for proj2 …`; second: `judge: in the <label> tab (show for proj) · …`. Release the first's lock: within 5 s the second's header no longer names it. Then a holder killed with `SIGKILL` (its files stay): within 5 s too. (10 runs.) | FR-021, FR-022, SC-006 |
| U18 | As U17; an agent in `proj` ends a turn the adapter does not recognise; the fake judge finds the question (show, proposal). | Within 5 s the second Neovim lists it with the same mark and proposal and counts the agent waiting; its details say `(in the <label> tab)`; no judge call and no `decision` record from the second. With `proj` registered in the second only after the decision: listed within 5 s of the registration. (10 runs.) | FR-023, FR-025, SC-007 |
| U19 | As U18; press `y` in the second, then repeat with `t` in the first. | One `authorized` record (`authorized_by = developer`) before one `sent`; the agent got the line once; after the agent works, the item is gone in both within 5 s. | FR-024, FR-025, SC-007 |
| U20 | As U18; rules change in the first (re-judge to `asked`); then the first exits and another agent's turn makes the second take the lock. | The second's item follows the new decision; after taking the lock the shared item stays listed with its decision until its turn ends; the other agent's turn is judged in the second; no turn is judged twice. | FR-023, FR-024 |

Every case runs in an isolated environment; no shared record is written outside the state folder (FR-026). Existing suites are updated where they assert old wording, never deleted (FR-032, SC-010).

## Live case

| Case | Steps | Expected | Covers |
| --- | --- | --- | --- |
| Q-live-019 | On the isolated server: create a workspace and a second tab; read the snapshot; `herdr tab rename <tab> "stats impl"`; read again. | `tabs[]` has `number` and `label`; before: `label == "2"`; after: `label == "stats impl"`, same `number`. | FR-012, FR-016 |

## Dogfooding (maintainer)

| Step | What | Pass when |
| --- | --- | --- |
| D1 | Open SpecForge and Herdr side by side on the real setup. | Workspace, tab and pane colours read as Herdr's; colours agreed with the maintainer (values recorded in verification.md). |
| D2 | Rename a tab by hand in the Herdr TUI. | The dashboard shows `tab N "<name>"` after the next snapshot. |
| D3 | A real `/speckit-clarify` turn in the inbox. | Options table and recommendation inside the band. |
| D4 | Two SpecForge tabs, judge on for one project; a turn only the judge finds. | Both headers say where the judge runs; the item appears in both; answering in the non-judge tab works. |
| D5 | A narrow window (40 columns) and the LazyVim setup. | Nothing cut in question or judge lines; separators fit. |
| D6 | Review 1's verifier: only the `?` page, isolated Herdr, synthetic project. | Registers the project and starts an agent in one try; steps where it got stuck are findings (SC-008). |
| D7 | The maintainer's verdict. | Parts told apart at a glance in every view (SC-011). |

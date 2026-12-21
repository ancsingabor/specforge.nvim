# Verification: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · [Specification](spec.md) · [Tasks](tasks.md) · [Validation guide](quickstart.md)

**Status:** implemented (`27d3762`); dogfooding passed after D1 was fixed (`f2bec58`, `93e77ba`) and rechecked by the maintainer on 2026-12-20. Review 1 (2026-12-21): accept with fixes; all five findings fixed (`31b39d3`). Review 2, the last one (constitution VI): accept with fixes; all three findings fixed (`f3593d7`). **Accepted by the maintainer on 2026-12-21** and merged into `main`.

## Automated checks (2026-12-20, working tree on top of 3ea16d2)

- `nvim --headless --clean -l tests/judge_rules.lua`: J1–J16, J8b and J17 (D1) pass (18/18). J4 runs its Send flow 10 times and J5 its Not now flow 10 times, each on a fresh waiting turn (SC-002, SC-003).
- `sh tests/offline.sh`: every offline suite passes, network denied (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 18 after the D1 fix; release.sh), exit 0.
- `sh tests/herdr_live.sh` against an isolated Herdr 0.9.5: every Q-live check passes (005, 006, 007, 008, 012, 014, 015, 016, 017, Q4), exit 0. No live check was added: 018 adds no Herdr method.
- `SPECFORGE_ONLY=W6` five times in a row: 5 of 5 (the race noted below).
- After the Review 1 fixes (2026-12-21): `judge_rules` 22/22 (J18, J19, J19b and J20 added; N1 and N2 checks added to J16 and J15); `sh tests/offline.sh` exit 0 with every suite passing; `sh tests/herdr_live.sh` ok on Herdr 0.9.5.
- After the Review 2 fixes (2026-12-21): `judge_rules` 25/25 (J21, J22, J23 added); `sh tests/offline.sh` exit 0 with every suite passing (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 25); `sh tests/herdr_live.sh` ok on Herdr 0.9.5.

### Changes to existing tests

- `tests/waiting.lua` W5, W6: 004-b and the checked-off 003-a have every task done, so a plan rule there now asks with `plan_all_done` ("every task in tasks.md is done") instead of `plan_no_task`. The facts line asserts the new text (`tasks 1/3 done · next task T002 … · input box unknown`).
- `tests/waiting.lua` W6: case 10 turns P1 off through `rules.update`. Under FR-009 that change judges alpha's waiting items again, and P8 (asked in case 6 when every task was done, its tasks unchecked again by `reset_files()` since) now gets S1's reply once. The assertion "nothing sent in cases 10 and 11" now checks for exactly that one send and its pane and text. The later "nothing sent after the restart" count includes it.
- `tests/waiting.lua` W6 case 10: P1 is turned off while P6's automatic reply is checked. The send asks with `rule_changed` as before. Under FR-009 one re-judge follows the change, because the change arrived while the turn was being judged, and it asks with `rule_disabled`. The case now checks both decision records of the turn. Before, it read whichever decision the item showed first, which raced.
- `tests/waiting.lua` W7: the facts block of the `ai` prompt now has the `tasks:` and `input box:` lines (`unknown` for the hand-built facts there).
- `tests/waiting.lua` W9: `m` on an audit row opens the kind field empty with the hint (FR-020), no longer with the question.
- `tests/waiting.lua` W10: S1's line in the rules view reads `S1 (built-in)`.

### Deviations from tasks.md

- T005: a `tasks.md` that is a broken symbolic link is `unreadable` (`broken link or vanished path`), not `no_file`; only a path with no entry at all is `no_file`, as for the folders.
- T006: the facts line puts `tasks ` only before the counts (`tasks 3/8 done`, `tasks all 8 done (8/8)`). The other states read on their own (`no tasks.md yet`, `tasks.md has no tasks`), as in the contract's examples.
- T010 (J1): an agent is placed on a feature only when its folder exists (004's FR-002). So the "no folder yet" state (`005-new`, and a checkout with no `specs/` at all) is checked through `observer.feature_facts`, `policy._facts_line` and `policy.build_input`, the same calls `judge_turn` makes. It is not checked through a waiting item.
- T012: `rules.on_change(fn)` returns a function that removes the listener. `inbox.stop()` calls it. `rules._reset()` clears signatures and the watch, but not listeners. `rules.watch()` does not create a missing rules folder, because the `agents` suite's A10 checks that nothing is written under the state folder. The inbox calls `watch()` on every update, so the watch starts once the folder exists, and every rules file found then counts as a change.
- T014: the re-judge cause travels on the judge's result (`result.rejudge`) into `judge_table`, rather than on the item, so the automatic reply's `authorized` record carries it too.
- T015: besides `judge_rec`, the policy runs the due re-judge after any recorded decision. An automatic reply's fresh checks may end in "ask" after the judge call ended.
- T021: a main checkout that changes from unknown to known (the repository read finishing after the first snapshot) is not a move. Only a lost project, another project, or another known main clears the mark.
- T018: `learn_selected`'s `on_done` gets `nil` (nothing saved), the rule (saved, no Send step because the item is gone or watched), `'not_now'`, or the send's outcome.

## Requirements

| Requirement | Checked by |
| --- | --- |
| FR-001, FR-002, FR-003 | J1 (five states, progress with next task), J2 (broken link stays an error; a 1 MiB + 1 byte `tasks.md` is unreadable, not done), J3 |
| FR-004 | J1 (`facts.tasks` of the judge input), J16 (`tasks:` in the prompt), W7 |
| FR-005, FR-006, FR-007 | J4 (10 runs: one `authorized` record by the developer naming `{list, id}`, then one `sent`), J6 (moved on: refused and recorded, nothing sent) |
| FR-008 | J5 (10 runs: nothing sent, no decision after the save; the next turn replies with the new rule once) |
| FR-009 | J7 (project vs shared change, `rejudge` with the `rule` record id), J8, J8b, J10 (another Neovim through the watch; own writes once), W6 case 10 |
| FR-010 | J9 (five automatic replies in a row: re-judged into `consecutive_limit`, nothing sent; a watched item is not re-judged) |
| FR-011 | J4 (no judge call and no decision for the held item after the save), J5, J8b |
| FR-012, FR-013 | J11 |
| FR-014 | J12 (registry remove, full refresh: no suffix, `judge: off (project unknown)`, no judge call) |
| FR-015–FR-019 | J13 |
| FR-020, FR-021 | J14 (decision's kind; suggested kind with `rules = {}`; failure; judge off; `fixed` gives none; never the question), W9 |
| FR-022 | J15 |
| FR-023–FR-026 | J16 |
| SC-001 | J1 |
| SC-002 | J4 (10 of 10) |
| SC-003 | J5 (10 of 10) |
| SC-004 | J7 |
| SC-005 | J11, J12 |
| SC-006 | J13 |
| SC-007 | J14, W9 |
| SC-008 | J16 (offline part); dogfooding step 2 |
| SC-009 | `tests/offline.sh`, `tests/herdr_live.sh` |
| SC-010 | dogfooding step 3 |

## Best-effort parts and their limits (spec, Assumptions)

- **The judge's use of the input box fact** is prompt behaviour. The fact and the instruction are in the prompt (J16). Whether a model follows them is checked on the P18 case in dogfooding.
- **The suggested kind** comes from the `ai` judge and may be too narrow or too broad; the developer edits it before saving.
- **The overlap warning** compares words: it may miss rules written very differently and may warn about rules that differ only by a "not". It shows both rules in full and never blocks a save.
- **The adapter's input box reading** may say `unknown` or `empty` for an unusual screen. The 007 screen check before any send still applies. Only the `claude` preset reads the box; `generic` and `line` report `unknown`.
- **The `m` hold is per Neovim** (Review 1 L1). While `m` is open, this Neovim's judge only asks for that item. Another Neovim on the same Herdr (for example the one holding the 014 judge lock) does not see the hold: it re-judges the same turn after the rule is saved and may reply automatically while this one asks "Send now?". The fresh checks before every send, `judge_replied` and `developer_replied` still allow at most one reply per turn from each side, and a reply never goes onto unsent text for `claude`. Use `m` in the Neovim that feeds the inbox.
- Known edge: a re-judge needs the item's question on the re-read screen. An item whose question the judge could not find (`question not read`) is not judged again after a rules change; its next turn is.

## Dogfooding (maintainer)

Done by the maintainer on 2026-12-20 in SpecForge's own repository, loading the 018 worktree, with the `ai` judge in `show` mode, on Claude Code v2.1.353 (Opus 5.5). The agent was asked "Ask me a question about dog names."

| Step | Result |
| --- | --- |
| 1. On the installed Claude Code, the `input_box` reading: `empty` after a reply; `text` after typing without Enter | `empty`: pass (facts line `· input box empty`, an earlier message visible above the box). `text`: pass after D1. With text typed in the box, a reply is refused ("Not sent: there is unsent text in claude's input box."). With the text deleted and Claude Code's dimmed suggestion showing, the reply goes through. |
| 2. The P18 case with the `ai` judge: an earlier reply visible, the box empty; the reason does not claim pending input (SC-008) | Pass. Reason: "The agent asked the user a question about dog names, as requested, and the input box is empty." Suggested kind: "Conversational question asking for the user's personal preference or opinion" (general, not the question). |
| 3. Save at least one rule with `m` and `Send` on a real waiting agent (SC-010) | Pass. `m` prefilled the suggested kind; P1 saved (`→ "Dorka"`, continues the plan: Yes); `Send 'Dorka' to claude now?` with `Not now` first; `Send` → `confirmed`. The `authorized` record has `authorized_by = developer`, `via = inbox`, `rule = {id = P1, list = …/specforge}`. The re-judge after the save showed `→ judging…`. The agent's next turn was judged with P1 and asked `every task in tasks.md is done` (P1 continues the plan; all 40 tasks done), as intended. |

### Findings

- **D1 (since 007, exposed by 018's Send now; fixed in two steps).** Text typed into the agent's input box and left there (step 1's check) was still there when `Send` ran, so the reply was appended to it: the agent got `DorkaDorka`. No check before a send looked at the input box; a `t` reply or an automatic reply would have done the same. Fix: the final screen check of every reply (`waiting_checks`: developer, Send now and judge) refuses with `input_not_empty` when the adapter reads the input box as `text`: "Not sent: there is unsent text in <agent>'s input box.", a `refused` record, nothing typed. `unknown` never refuses (adapters that cannot tell keep today's behaviour). New J17 replays the case (Send now and `t` refused while `Dorka` is in the box; sent once it is empty).
  - **Recheck, second step.** After deleting the text, the send was still refused. Claude Code had filled the empty box with a dimmed suggested prompt (`❯ Only when she's in trouble`). The plain text Herdr gives (`format = 'text'`; `strip_ansi = false` changes nothing there) cannot tell it from typed text. A capture with `format = 'ansi'` showed it as `ESC[2m…` (faint), while typed text was bright white. Fix: for an adapter with `input_box`, the core reads the screen once more with `format = 'ansi'` and passes it as `input_box(screen, ansi)`. The `claude` preset drops dimmed text, and content without the coloured screen is `unknown` (never refuses), not `text`. The judge's `input box` fact uses the same reading, so a suggestion is no longer reported as typed text. On the maintainer's captured screens: plain only → `unknown`, with colours → `empty`. J16 has the captured shapes (typed bright → `text`, dimmed suggestion → `empty`, typed text before a suggestion → `text`); J17 sends once only the suggestion is left. Rechecked by the maintainer on the installed Claude Code: pass.

## Reviews

### Review 1 (2026-12-21, independent agent): accept with fixes

Suites run by the reviewer on `6b58438`: `judge_rules` 18/18, `offline.sh` exit 0, `herdr_live.sh` ok (0.9.5). No assertion was weakened; W6's change is stricter than before.

| ID | Class | Finding | Decision and fix |
| --- | --- | --- | --- |
| B1 | Blocker | A re-judge skipped the "decided this turn" check, so after an automatic reply that was not taken (`not_confirmed`) or failed (`send_failed`), saving any rule could send the same reply again in that turn. Proven with a probe. | Fixed. `audit.history` records the turns where the judge sent (`judge_sent`, from `authorized` records by the judge or the first version's policy); `decide` asks with `judge_replied` ("the judge already replied in this turn"). A refused send writes no `authorized` record, so it does not block. J18. |
| L1 | Limitation | The `m` hold was checked only before a re-judge started; a re-judge already running could reply automatically while the save dialog was open, and the Send step was then skipped without a word. With two Neovims the hold is not shared. | Fixed in this Neovim: `decide_item` and `auto_send` ask with `rule_being_saved` while `m` is open or a rule was saved for the turn; a skipped Send says "Rule Px saved; <agent> was answered meanwhile, so nothing to send." J19, J19b. The two-Neovim case is documented under best-effort limits. |
| L2 | Limitation | A rules change was dropped for every item while any send was in progress. | Fixed: the item becomes due (`rejudge_due`) and is judged once the send ends. J20. |
| N1 | Note | `ESC[38:2::r:g:b m` (colon form) was misread, its last field taken as a dim code, so typed text could read `empty`. | Fixed: a colon group is one parameter. Check in J16. |
| N2 | Note | The overlap warning fired for most suggested kinds, which start with "asks". | Fixed: "asks", "ask" and "asking" are filler words. Check in J15. |

### Review 2 (2026-12-21, independent agent, the last one): accept with fixes

Suites run by the reviewer on `31b39d3`: `judge_rules` 22/22, `offline.sh` exit 0, `herdr_live.sh` ok (0.9.5). The Review 1 fixes close their findings: `judge_replied` blocks only turns with an `authorized` record by the judge (not a refusal, not a later turn, and still after a restart); the hold cannot leak into later turns; a due re-judge never runs twice. Safety sweep (constitution III/IV): nothing new beyond the documented two-Neovim limit. Each finding was proven with a probe.

| ID | Class | Finding | Decision and fix |
| --- | --- | --- | --- |
| L1 | Limitation | `m` opened while the judge decided records "a rule is being saved"; cancelling `m` then left the turn stuck: no re-judge, so the rule's automatic reply never came. | Fixed: cancelling `m` judges the turn again when it was held this way (cause `hold_released`). J21. |
| L2 | Limitation | A re-judge due during a send stayed stuck when Herdr's connection changed hands (`handover()` released the send without `release`). | Fixed: `handover()` runs the due re-judges (`sends_ended`). J22. |
| N1 | Note | `m` pressed while an automatic reply ran its fresh checks: the judge's reply was still typed, and "Send now?" was offered for a turn already answered. | Fixed: just before typing, a judge reply refuses with `rule_being_saved` while the item is held ("Not sent: a rule is being saved for <agent>'s question."); `m` does not offer Send while the item is being sent or once the judge sent in the turn, and says it was answered meanwhile. J23 (also covers the hold in the send path, which Review 1's J19 did not). |

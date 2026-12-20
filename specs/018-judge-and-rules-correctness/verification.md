# Verification: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · [Specification](spec.md) · [Tasks](tasks.md) · [Validation guide](quickstart.md)

**Status:** implemented; automated checks pass. Waiting for the maintainer's dogfooding (below) and the reviews (at most two, constitution VI).

## Automated checks (2026-12-20, working tree on top of 3ea16d2)

- `nvim --headless --clean -l tests/judge_rules.lua`: J1–J16 and J8b pass (17/17). J4 runs its Send flow 10 times and J5 its Not now flow 10 times, each on a fresh waiting turn (SC-002, SC-003).
- `sh tests/offline.sh`: every offline suite passes, network denied (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 12, judge_rules 17; release.sh), exit 0.
- `sh tests/herdr_live.sh` against an isolated Herdr 0.9.5: every Q-live check passes (005, 006, 007, 008, 012, 014, 015, 016, 017, Q4), exit 0. No live check was added: 018 adds no Herdr method.
- `SPECFORGE_ONLY=W6` five times in a row: 5 of 5 (the race noted below).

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
- Known edge: a re-judge needs the item's question on the re-read screen. An item whose question the judge could not find (`question not read`) is not judged again after a rules change; its next turn is.

## Dogfooding (maintainer)

To be done by the maintainer, as in [quickstart](quickstart.md), "Dogfooding".

| Step | Result |
| --- | --- |
| 1. On the installed Claude Code, capture the pane (`pane.read`) right after a reply: `input_box` reads `empty`; type without Enter: `text` | |
| 2. The P18 case with the `ai` judge: an earlier reply visible, the box empty; the reason does not claim pending input (SC-008) | |
| 3. Save at least one rule with `m` and `Send` on a real waiting agent (SC-010) | |

### Findings

(none yet)

## Reviews

(none yet)

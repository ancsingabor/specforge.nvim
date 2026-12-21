# Validation Guide: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · [Specification](spec.md) · [Judge contract](contracts/judge.md) · [Rules contract](contracts/rules.md) · [Data model](data-model.md)

## Prerequisites

- Neovim 0.10+ (developed on 0.12.2), Git, macOS or Linux.
- Never use the maintainer's own state or Herdr session. The suite sets every `XDG_*` folder and `HERDR_SOCKET_PATH` to temporary paths.

## Run

```sh
nvim --headless --clean -l tests/judge_rules.lua   # J1–J16
tests/offline.sh                                   # every offline suite, now including judge_rules
```

## Offline cases (`tests/judge_rules.lua`)

Fixture: isolated state folder; a scratch Spec Kit repository `proj`, registered, with the judge on (`show`, or `auto` where stated) and the fake judge `tests/fixtures/fake_judge.lua` (scripted results, records its inputs). Features: `001-done` (8/8 checked), `002-progress` (3/8), `003-notasks` (spec and plan, no `tasks.md`), `004-empty` (`tasks.md` with no task line), and a branch `005-new` with no `specs/005-new/`. The fake Herdr server and fake waiting agents of the `waiting` suite. Screens shaped like Claude Code's for the `claude` adapter.

| Case | Steps | Expected | Covers |
| --- | --- | --- | --- |
| J1 | A waiting item on each of `001`–`005`. | Facts lines: `all 8 done (8/8)`, `3/8 done · next T004 …`, `no tasks.md yet`, `tasks.md has no tasks`, `no feature folder yet`. The fake judge's `facts.tasks` texts are the same five, all different. No `could not be read`. | FR-001, FR-002, FR-003, FR-004, SC-001 |
| J2 | Make `specs/002-progress` a broken symbolic link; a `tasks.md` over 1 MiB in another feature. | `could not be read (…broken link…)`; `tasks.md could not be read (…)`, not "all done". | FR-001, FR-003 |
| J3 | Plan rule S1 named on `003` and on `001`. | Asked, reasons `there is no tasks.md yet` and `every task in tasks.md is done`. | FR-001 |
| J4 | (10 runs) `m` on a waiting item (show mode), save a project rule, choose `Send`. | One `authorized` record (`authorized_by = developer`, `rule = {list, id}`) before one `sent`; the agent got the line once; no re-judge of that item. | FR-005, FR-006, FR-007, FR-011, SC-002 |
| J5 | (Not now: 10 runs) As J4 in `auto` mode with the new rule fitting, choose `Not now`. | Nothing sent; no decision record for this turn after the save; the item still waits. Next turn of the agent: the judge names the new rule and replies once. | FR-008, FR-011, SC-003 |
| J6 | As J4, but the agent moves on (new completion) before `Send`. | Refused with the reason, recorded `refused`; nothing sent. | FR-006 |
| J7 | Two waiting items in `proj`, one in `proj2`; edit a `proj` rule, then a shared rule. | Project change: the two `proj` items judged again once each, `proj2` not. Shared change: all three once. Each new decision record has `rejudge` with the `rule` record's id. | FR-009, SC-004 |
| J8 | A rule change while one item's judge call is pending, then two more changes before it ends. | That item is judged at most once more after the call, never in parallel. | FR-009 (edge case) |
| J8b | Cancel `m` at the reply input while a `proj` rule is changed. | Exactly one re-judge after the cancel; its record names that list and that change's `rule` record. | FR-009, FR-011 |
| J9 | `auto`, an agent with 5 judge replies in a row, a rule change. | Re-judged, asked with `consecutive_limit`; nothing sent. An item already answered (watched) is not re-judged. | FR-010 |
| J10 | A rule written to the rules folder by a second Neovim process (a child `nvim --headless`). | The judging Neovim sees the change through the watch and re-judges once; its own writes are not counted twice. | FR-009 |
| J11 | A waiting item of an agent outside every registered project. `m` on it. | Details show `judge: off (project unknown)`; the save flow's list question says `project unknown: only the shared list`. With the judge off for every project, no judge line. | FR-012, FR-013, SC-005 |
| J12 | A placed item with `→ would ask`; remove its worktree from the registry (as 016 D3). | Next snapshot: no suffix, `judge: off (project unknown)`, no new judging. | FR-014, SC-005 |
| J13 | Rules view: `D` on S1 → `Disable instead`; then `D` → `Delete`; `S`; `S` again. Also edit S1's reply, then `S`. | Disabled S1 kept; deleted; restored with the original kind and reply, `rule` record `restore`, every other rule byte-for-byte equal; `already present` twice (also for the edited S1). S1 shows `(built-in)`. | FR-015–FR-019, SC-006 |
| J14 | `m` with a fake decision `kind`; `m` with no kind and the `ai`-shaped fake judge giving a kind; giving an error; the judge off everywhere. Also the `fixed` judge. | Prefill = the decision's kind; `suggesting…` then its kind; empty with the hint; empty with the hint and no call. `fixed` gives no kind. The question text is never the default. | FR-020, FR-021, SC-007 |
| J15 | Save `Should I run the tests?` then `Should I not run the tests?` (project); save a rule whose reply equals S1's; save `asks which colour to use`. | Warnings for the first two pairs, with both rules' id, list, kind and reply echoed; `Save anyway` saves, `Cancel` does not. No warning for the third. | FR-022 |
| J16 | `claude.input_box` on: an empty box under an earlier sent reply; typed text; a `Try "…"` placeholder; a numbered menu; no box. The `generic` adapter and a raising custom adapter. The fake judge's input. | `empty`, `text`, `empty`, `unknown`, `unknown`; `unknown`, `unknown`. The judge input and the facts line carry it; the prompt (`provider.judge_prompt`) holds the trust instruction. `start_ready` results unchanged on the 008 cases. | FR-023–FR-026, SC-008 (offline part) |

## Existing suites

`waiting`, `inbox` and `usage` stay green. Cases that assert the old wording (`next task none (tasks.md has no unchecked task)`, `could not be read` for a missing folder) or the `fixed` judge's kind are updated to the new texts.

## Dogfooding (maintainer)

1. On the installed Claude Code, after a reply: capture the pane (`pane.read`) and check `input_box` reads `empty`; type without Enter: `text` (R8; record in `verification.md`).
2. Repeat the P18 case with the `ai` judge: an earlier reply visible, the box empty. The reason must not claim pending input (SC-008, best-effort).
3. Save at least one rule with `m` and `Send` on a real waiting agent (SC-010).

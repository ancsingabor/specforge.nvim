# Implementation Plan: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · **Date** 2026-12-20 · [Specification](spec.md)

## Summary

Findings P11, P15, P16, P17 and P18 from the 2026-12-19 playground, and D2 and D3 from 016's dogfooding: what the judge is told, and how rules are made.

The design:

- **Task facts (FR-001–FR-004, D2):** `observer.feature_facts` adds `tasks = {state, done, total}`, with states for no folder yet, no `tasks.md`, no tasks, N/M done, all done, and unreadable. A missing folder is a fact, not an error; a broken link stays an error; a `tasks.md` that was not read is no longer "all done". One function renders the facts line and the judge's facts block, so the two always agree (R1).
- **Suggested kind (FR-020, FR-021):** the `ai` prompt always asks for a general `kind`. The `fixed` judge stops using the question as its kind. `learn()` never prefills the question. When the item has no kind, `m` makes one kind-only `ai` judge call (the same schema, with an empty rules list), with `suggesting…`, and falls back to an empty field with an example hint (R2).
- **Re-judge on a rule change (FR-009–FR-011):** `rules.lua` signals every change: its own writes directly, other Neovims' writes through a watch on the rules folder (as 016's registry watch). In the Neovim that holds the judge lock, the waiting items covered by the changed list are re-read and judged again once, through the unchanged `decide()` and send path. The decision record notes `rejudge` (R3).
- **"Send now" (FR-005–FR-008):** `m` holds the item against re-judging, and after a save asks `Send '<reply>' to <agent> now?` `Not now` / `Send`. Send is the developer-reply path, with every 006/007 check and the audit record first, plus `rule = {list, id}`. Not now keeps the hold for the turn (R4).
- **Unknown project (FR-012–FR-014, D3):** `judge: off (project unknown)` in the details, the save flow says why only the shared list is offered, and an item that loses its placement loses its judge mark (R5).
- **Starter rule (FR-015–FR-019):** `S1 (built-in)` in the rules view, `Disable instead` when deleting it, and `S` to restore it, never overwriting (R6).
- **Overlap warning (FR-022):** a local word comparison that keeps negations, and the full texts of both rules shown before `Save anyway` / `Cancel` (R7).
- **Input box fact (FR-023–FR-026):** a new optional adapter function `input_box(screen)` (`empty`, `text`, `unknown`); `claude` implements it from 008's `start_ready` search. The judge gets it as a fact and is told to trust it (R8).

**Spec notes at planning:** (1) the offer after `t` comes only after a sent reply, so the "Send now" step occurs only after `m`; the spec's Assumptions already say so. (2) `judge: off (project unknown)` is shown when the judge is on for at least one project; with the judge off everywhere it would be noise on every item. (3) "An AI judge is configured" is defined in R2. These three are added to the spec's Assumptions; stories and acceptance are unchanged.

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | Lua in Neovim 0.10+ (developed on 0.12.2), using `vim.uv`. |
| **Primary Dependencies** | None new. The model provider through 002's boundary (`judge` schema unchanged). Herdr 0.9.5: only `pane.read`, already used. |
| **Storage** | Rules files: format unchanged; `restore` is a new `rule` audit action. Audit records: additive fields (`judge.facts.tasks`, `judge.facts.input_box`, `judge.rejudge`, `authorized.rule`). |
| **Testing** | New offline suite `tests/judge_rules.lua` (J1–J16), added to `tests/offline.sh`. Existing suites updated where they assert old wording. No new live Herdr check (no new Herdr method); the input box reading is checked on the installed Claude Code during dogfooding. |
| **Target Platform** | macOS (primary) and Linux. |
| **Project Type** | A Neovim plugin (`lua/specforge/`). |
| **Performance Goals** | Facts: one more `lstat` for a missing folder, and the count in the same pass over `tasks.md`. A re-judge costs one pane read and one judge call per covered waiting item, once per change. The rules watch: one `fs_event` handle and a 200 ms debounce. |
| **Constraints** | The judge never writes sent text; only a rule's reply or the developer's text is sent (007). Every send goes through `send_reply`'s checks and writes its audit record first. One judge per project across Neovims (014 lock). Tests never touch the maintainer's state or Herdr session. |
| **Scale/Scope** | About 60 lines in `observer.lua`, 150 in `policy.lua`, 170 in `rules.lua`, 120 in `inbox.lua`, 40 in `adapters/claude.lua`, 15 in `provider.lua`, 5 in `judges/fixed.lua`, 10 in `audit.lua`; a test suite of about 450 lines. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass | Unchanged. The suggested kind and the judge's reason stay labelled `derived`. |
| II: local-first | Pass | Unchanged. The kind-only call uses the provider the developer already uses for judging. |
| III: deterministic coordination | **Conditional:** re-judging a turn already decided | **Pass.** A re-judge re-reads the pane and continues only when the turn's fingerprint still matches; every send re-checks state, completion and screen. The last decision record of a turn is the one restored after a restart. Agent prose (the judge's reading of the screen) never establishes anything: the input box fact comes from the adapter. |
| IV: bounded autonomy | **Conditional:** a send after a rule save | **Pass.** "Send now" is a developer action after an explicit `Send`, recorded `authorized_by = developer` with the rule named. Automatic replies after a re-judge stay under `decide()` (5 in a row, one reply per turn, plan checks) and the 014 lock. "Not now" blocks any send in that turn. The starter rule is never re-created without the developer's `S`. |
| V: isolation and security | Pass | The kind-only call sends the same masked screen and facts as a judge call, never a rule's reply; for an unknown project only when the developer already uses the `ai` judge. Rules stay in the state folder. Tests use isolated folders and synthetic projects. |
| VI: evidence-based completion | Pass | J1–J16 map to FR-001–FR-026 and SC-001–SC-009 ([validation guide](quickstart.md)); dogfooding covers SC-008 and SC-010. Best-effort parts (the judge following the input box fact, the suggested kind, the overlap warning, the adapter's reading) are stated in the spec's Assumptions. At most two reviews. |
| VII: replaceable integrations | **Conditional:** a new adapter capability | **Pass.** `input_box` is optional; adapters without it report `unknown`, and the core holds no agent-specific parsing. The claude reading is validated on the installed Claude Code in dogfooding (R8). No Herdr method added. |
| VIII: incremental delivery | Pass | Smallest change inside the existing modules; no new module. Dogfooded on SpecForge. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Judge contract](contracts/judge.md) · [Rules contract](contracts/rules.md) · [Validation guide](quickstart.md)

```text
specs/018-judge-and-rules-correctness/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── judge.md
│   └── rules.md
├── checklists/requirements.md
└── tasks.md            # /speckit-tasks
```

### Source code (repository root)

```text
lua/specforge/
├── observer.lua        # feature_facts(): tasks {state, done, total}; lstat for a missing folder (D2); task_counts(raw)
├── policy.lua          # tasks_text(); facts_line() with tasks and input box; build_input(): facts.tasks, facts.input_box;
│                       #   decide(): plan_no_tasks_file, plan_all_done; lines(): "judge: off (project unknown)";
│                       #   judge_turn(..., opts.rejudge); record rejudge; rules_changed(list, info); suggest_kind(it, cb)
├── inbox.lua           # place_item(): clear the decision on a lost placement (D3); rejudge(it, cause);
│                       #   learn_selected(): hold, kind-only call, Send now; send_reply(): auth.rule on the record;
│                       #   input box reading (pcall adapter.input_box) passed to the judge
├── rules.lua           # learn(): no question prefill, hint, unknown-project prompt, overlap step; overlaps();
│                       #   is_builtin(), restore_starter(), D on S1, S key, "(built-in)"; on_change(), watch()/unwatch()
├── provider.lua        # judge_prompt(): tasks and input box facts, the trust instruction, always a kind when waiting
├── judges/fixed.lua    # kind = nil
├── adapters/claude.lua # input_box(screen); start_ready() built on it
└── audit.lua           # history(): last decision wins; reason texts plan_no_tasks_file, plan_all_done
tests/
├── judge_rules.lua     # new offline suite, J1–J16
├── offline.sh          # runs tests/judge_rules.lua
├── waiting.lua         # updated wording / fixed-judge kind assertions
└── inbox.lua           # updated wording where asserted
specs/007-waiting-agents/contracts/  # unchanged; 018's contracts amend them
README.md               # one paragraph: Send now after m, restore starter, the input box fact
```

**Structure decision:** the change stays inside the existing modules. `observer.lua` owns facts, `policy.lua` the judge and its decisions, `inbox.lua` items and sends, `rules.lua` the rules and their view, adapters the agent-specific reading.

## Complexity Tracking

No violations to justify.

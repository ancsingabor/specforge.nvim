# Research: Judge and Rules Correctness

**Feature** 018-judge-and-rules-correctness · **Date** 2026-12-20 · [Specification](spec.md) · [Plan](plan.md)

Each item gives the finding, the decision, and the alternatives considered. "Code reading" means the current `main` (7b5320c).

## R1. Where the task facts come from, and why they blur (FR-001–FR-004, D2)

**Finding (code reading).** `observer.feature_facts(checkout, feature_id, cb)` resolves `specs/`, then `read_feature()`, then reads `tasks.md` if it is a file of at most `MAX_TASKS_BYTES` (1 MiB), and keeps only `next_task(raw)`: the first `- [ ]` line. Five different states end up as two:

| State | Today |
| --- | --- |
| No `specs/<id>/` folder yet | `cb(nil, 'Feature folder cannot be read: broken link or vanished path')` → `facts: could not be read (…)` (D2) |
| Folder, no `tasks.md` | `next_task = nil` → `next task none (tasks.md has no unchecked task)` (P11) |
| `tasks.md` with no task lines | the same |
| Every task checked | the same |
| `tasks.md` larger than 1 MiB | the same: a file that was not read looks "all done" |

`resolve_within` returns kind `absent` for both a missing path and a symbolic link whose target is gone (`realpath` gives `ENOENT` for both).

**Decision.**
- `feature_facts` adds a `tasks` table: `{state, done, total}`, with `state` one of `no_folder`, `no_file`, `empty`, `progress`, `done`, `unreadable` (and `reason` for `unreadable`). A pure `observer.task_counts(raw)` counts `- [ ]` and `- [x]`/`- [X]` lines (the same line pattern `next_task` uses), and `next_task` keeps its meaning.
- A feature folder or `specs/` folder that resolves `absent` is checked with one `lstat`. No entry at all → `tasks.state = 'no_folder'`, returned as facts, not as an error (D2). An entry that exists (a broken link) → the error, as today.
- `tasks.md` absent → `no_file`. Too large, not a file, or unreadable → `unreadable` with its reason.
- The facts line and the judge prompt both render from `tasks` through one function, `policy.tasks_text(facts)` (FR-004): "no feature folder yet", "no tasks.md yet", "tasks.md has no tasks", "3/8 done · next T004 …", "all 8 done (8/8)", "tasks.md could not be read (<reason>)".
- `decide()` keeps `plan_no_task` for a plan rule without a next task, and adds two clearer codes for its reason text: `plan_no_tasks_file` ("there is no tasks.md yet") and `plan_all_done` ("every task in tasks.md is done"). Both still mean "ask".

**Alternatives.** A separate facts call for counts: a second read of the same file. Treat a broken link as "no folder yet": hides a real problem.

## R2. The judge's suggested kind, and where the literal question came from (FR-020, FR-021, P15)

**Finding (code reading).** The `judge` schema already has `kind`, and the `ai` prompt asks for it only "when no rule fits". `rules.learn()` prefills `t.kind or t.question`, so with no kind the literal question is used. The `fixed` judge sets `kind` to the question's first line (judge contract): a second source of the literal question. An item of an unknown project has no decision at all, so `m` always got the question (the playground case).

**Decision.**
- The `ai` prompt always asks for a general `kind` when `waiting` is true (one line, a description of the sort of question, never the question itself; FR-021). The schema does not change.
- The `fixed` judge returns `kind = nil` (it cannot generalise). Judge contract amended.
- `rules.learn()` never falls back to `t.question` for the kind (FR-020). With no kind it opens the input empty, with the hint in the prompt: `Kind of question (e.g. asks whether to continue with the next task): `.
- **Kind-only call on `m`** (clarification 3): when the item's decision has no kind, `m` runs the `ai` judge once with the item's screen, facts, input box reading and **an empty rules list**, and uses only the result's `kind`. It reuses the `judge` schema, validation, time limit and usage record (013), so no new provider kind is added. `waiting`, `question` and `rule` of that result are ignored; nothing is decided, recorded as a decision, or sent. While it runs, `Kind: suggesting…` is shown (notify); on error, time-out, `waiting = false` or no kind, the field opens empty with the hint.
- **"An AI judge is configured"** means: the item's project has the judge on with judge `ai`; or, for an item whose project is unknown, at least one project in `vim.g.specforge.judge.projects` has the judge on with judge `ai`. The screen goes only to a provider the developer already uses for judging. With no such project, no call is made. The time limit is the judge's `timeout_ms`.

**Alternatives.** A new provider request kind `kind` with its own schema: more code for the same answer. Building a kind locally by replacing IDs (clarification option C): rejected in clarification.

## R3. Re-judging when the rules change (FR-009–FR-011, clarifications 1 and 4)

**Finding (code reading).**
- A turn is judged once: `judge_rec` sets `rec.judged`, and `policy.judge_turn` returns `restored` when the audit history already has a decision for the turn's completion marker.
- `audit.history().decided[completion]` keeps the **first** decision record.
- The judge runs in one Neovim per project (`judgelock`, 014). Rules can be changed in any Neovim (the rules view or `m` in any SpecForge tab), and the files are shared in `stdpath('state')/specforge/rules/`.
- Rule files carry their list in `project` (`"shared"` or the canonical main checkout).

**Decision.**
- **Change signal.** `rules.lua` keeps a signature (size, mtime, and a hash of the content) per rules file. After its own successful write it updates the signature and calls its listeners with the list key. A `uv.new_fs_event` watch on the rules folder (started with the inbox watcher, 200 ms debounce, as 016's registry watch) compares signatures on each event and calls listeners for files whose signature changed, with the list key read from the file's `project` field (a deleted file: the key remembered for that path). Own writes are not reported twice, because their signature is already current.
- **Who is re-judged** (clarification 4). `policy.rules_changed(list_key, cause)`: for `shared`, every listed waiting item; for a project key, the items whose `rules_main(it)` canonicalises to it. Of those, only items that are listed, `type = 'waiting'`, not watched after a send (`I.watches`), not mid-send, with the judge on and held by this Neovim (`judge_on`), and not held by a "Not now" (R4).
- **How.** `inbox.rejudge(it, cause)` re-reads the pane's visible screen (one read), recomputes the adapter's waiting parse, and continues only when the fingerprint still matches the item's question (otherwise the turn changed and the normal update path handles it). It then calls `policy.judge_turn(it, lines, wp, cb, {rejudge = cause})`, which skips the "already decided" check, and `policy.decide_item(it, result)` as usual. The decision record carries `rejudge = {cause = 'rule_change', list, rule_record}`, where `rule_record` is the id of the `rule` audit record that changed the list (or `null` for a change seen through the watch from another Neovim).
- **Once per change.** If an item's judge call is running when a change arrives, `it.rejudge_due = true`, and one re-judge runs when the call ends (edge case). Further changes while it is due do not add more. Each later change after that re-judge is its own change.
- **Safety.** `decide()` is unchanged: the 5-in-a-row limit, one reply per turn (`developer_replied`), the task-already-replied check and the plan checks apply. Auto mode sends through `auto_send`, with its fresh checks and `waiting_checks` (state, completion, screen) in `send_reply`.
- **History.** `decided[completion]` keeps the **last** decision record (a send still sets `true` and wins), so after a restart the item shows the latest decision.

**Alternatives.** Re-judge from the rules view's Neovim only: it may not hold the judge lock, and two Neovims could reply. Poll the files: a 016-style watch is already proven. Re-judge without re-reading the screen: the item's stored lines are not kept, and the screen may have changed.

## R4. "Send now" after saving a rule from a waiting item (FR-005–FR-008, FR-011, clarification 1)

**Finding (code reading).** `m` calls `rules.learn(main, {question, kind}, on_done)` and ignores the result. The offer after `t` runs only after the developer's reply is `sent` (`offer_learning` in `M.reply`), when the item is already being watched, so it is never "still waiting".

**Decision.**
- `inbox.learn_selected` sets `it.rejudge_hold = it.completion` **before** opening the save flow, so a rule change (its own or another tab's) does not re-judge this item while the developer chooses (FR-011).
- After `rules.learn` returns a rule, and the item is still listed, waiting and not watched: `vim.ui.select({'Not now', 'Send'}, {prompt = "Send '<reply>' to <agent> now?"})`. `Not now` is first, so a stray Enter sends nothing, as for the learning offer.
- **Send** calls `send_reply(it, rule.reply, {by = 'developer', via = 'inbox', action = 'inbox.reply', rule = {list, id}})`. This is the developer-reply path: the answer `select` is the confirmation, then `waiting_checks` (state, completion, screen), the `authorized` record with `authorized_by = 'developer'` and the new `rule` field written before sending, one try, and the watch. Sets `developer_replied`, so the judge cannot reply again in the turn.
- **Not now**, a refused Send, or the item no longer waiting: the hold stays for this completion; the next turn (a new completion) is judged normally with the new rule (FR-008).
- **Cancel** of the save flow (no rule saved): the hold is cleared; if a rule change was skipped meanwhile (`it.rejudge_missed`), one re-judge runs now.
- The offer after `t` is unchanged and has no Send step: its item has already been answered.

**Alternatives.** Send as part of the save confirmation (P16's other proposal): one fewer step, but it hides the send inside a rule dialog. Clear the hold on Not now and let the re-judge decide: rejected in clarification 1.

## R5. Unknown project, and a lost placement (FR-012–FR-014, D3)

**Finding (code reading).** `place_item()` runs on every snapshot and overwrites `project`, `main` and `feature`, but never `decision`. For `project = nil`, `policy.mode_for` is `off`, `judge_on` returns nil, and `policy.lines()` returns nothing, so the details show no judge line (P15). An item that had a decision before its worktree was removed keeps it (D3). `rules.learn` offers only `All projects` when `main` is unknown, without a word.

**Decision.**
- `place_item` compares the old and new `(project, main)`. When the item had a placement and loses it (or moves to another project), `decision`, `judge_mode` and the "Not now" hold are cleared. An item whose judge call is still running drops its late result (existing `decide_item` check: mode `off`).
- `policy.lines(it)` returns `{ 'judge: off (project unknown)' }` for a waiting item with `project == nil`, **when the judge is on for at least one project**. With the judge off everywhere, nothing is shown, as today: the line would only be noise for a developer who does not use the judge. (Planning note added to the spec's Assumptions.)
- `rules.learn` with no project: the list question is `Save to (project unknown: only the shared list, used in every project):` with the one option `All projects`.

**Alternatives.** Refuse `m` until the project is known: rejected in specification (Assumptions). Keep the mark but dim it: slice D's styling, and still a stale statement.

## R6. The starter rule: marking, delete, restore (FR-015–FR-019)

**Finding (code reading).** `STARTER` has `made = {by = 'starter'}`. A missing `shared.json` reads as the starter only; any written file is taken as is, so a deleted S1 never returns. `validate()` allows any unused `S<n>` below `next`; `next` is never lowered, so S1 can be re-added without a collision.

**Decision.**
- **Built-in** means `id == 'S1'` and `made.by == 'starter'` in the shared list. An edited S1 keeps `made`, so it stays built-in (edge case).
- The rules view shows `S1 (built-in)` in its line (text only; colour and grouping are slice D).
- `D` on S1: `vim.ui.select({'Disable instead', 'Delete', 'Cancel'}, {prompt = 'S1 is the built-in starter rule. Disable it instead?'})`. `Disable instead` → `update(…, {enabled = false})`. Other rules keep `Delete P2?`.
- New key `S` in the rules view (and `M.restore_starter()`): when the shared list has no S1, insert a copy of `STARTER` at the top, with `made = {time = now, by = 'starter'}`, write a `rule` audit record with `action = 'restore'` first, then write the file. When S1 is present in any state: `S1 is already present.` and nothing is written. An invalid shared file refuses as every change does. The header line lists `[S] restore starter`.

**Alternatives.** Re-create S1 whenever it is missing at read time: overrides the developer's choice to delete it. Store a `deleted_starter` flag: not needed, since restore is explicit.

## R7. Overlap warning (FR-022, clarification 2)

**Decision.** A pure `rules.overlaps(kind, reply, list_key)`:
- **Words:** the lower-cased words of the kind (letters and digits, Unicode-safe via `vim.split` on non-word characters), minus a short fixed list of English filler words (`a an the to of and or is it this that whether only for with in on`). Negations such as `not`, `no` and `never` are kept on purpose.
- **Overlap:** `shared / min(#a, #b) ≥ 0.6` with at least 2 shared words, or replies equal after trimming and lower-casing.
- **Compared with:** enabled rules of the target list, plus the shared list when saving to a project list.
- **Shown:** before saving (after the risky-step question), an echo of every overlapping rule and the new one, each as `<id> (<list>): <kind> → "<reply>"` (new: `new (<list>)`), then `vim.ui.select({'Save anyway', 'Cancel'}, {prompt = 'This rule overlaps <ids>. Save anyway?'})`. The same check runs on edits of kind or reply in the rules view, against the other rules.

Best-effort, as the spec states. The example of the clarification ("Should I run the tests?" vs "Should I not run the tests?") warns, with both texts shown.

**Alternatives.** Ask the judge (clarification option B), or exact duplicates only (option C): rejected in clarification.

## R8. The input box reading (FR-023–FR-026, P18)

**Finding (code reading).** 008 added `claude.start_ready(screen)`: true only for an input box at the bottom with an empty prompt line and no numbered menu. It returns a boolean, so "text typed" and "no box found" are the same `false`. The adapter contract (007) has no input box function. The judge input has `screen`, `hint`, `adapter_parse`, `rules`, `facts`, `kind`.

**Decision.**
- New **optional** adapter function `input_box(screen) → 'empty' | 'text' | 'unknown'` (pure). The core calls it with `pcall` and treats a missing function, an error or any other value as `unknown` (FR-023, FR-026). `generic` and `line` do not define it.
- `claude.input_box`: the same search as `start_ready` (prompt line within the bottom lines, a box line within 3 lines above it). A numbered menu in the box → `unknown` (the box is not the input then). Prompt content empty or the dimmed `Try "…"` suggestion → `empty`; any other content → `text`; no prompt or no box → `unknown`. `start_ready` becomes `input_box(screen) == 'empty' and not read(screen).understood`, so 008 behaves as before.
- The reading is taken on the same screen the judge sees, stored in `facts.input_box`, shown in the facts line (`· input box empty`), and given to the judge in the facts block (`input box: empty (read by the agent's adapter)`).
- The `ai` prompt adds: "The facts give the input box as read by the agent's adapter. When it says empty or has text, trust it over your own reading of the screen: text above the input box is already sent. When it says unknown, read the screen yourself."
- The 007 screen check before any send is unchanged.

**Validation against the real agent (constitution VII).** The claude preset's box shapes were validated in 008's dogfooding, and the offline suites test `start_ready` on screens shaped like Claude Code's. The live Herdr checks drive fake agents, not Claude Code. So `input_box` is tested offline on the same kind of screens (an empty box under an earlier, sent reply; typed text; a menu; no box), and checked once on the installed Claude Code during dogfooding: a screen captured with `pane.read` right after a reply must read `empty`, and after typing without Enter must read `text`. The result is recorded in `verification.md`.

**Alternatives.** Let the core strip the last message from the screen: agent-specific parsing in the core (FR-026). Give the judge only the lines above the box: changes what the judge sees for every agent.

## R9. Testing

**Decision.** A new offline suite `tests/judge_rules.lua` (J1–J16, [validation guide](quickstart.md)), added to `tests/offline.sh`. It uses the fake Herdr server and fake judge (`tests/fixtures/fake_judge.lua`) of the `waiting` suite, isolated `XDG_*` folders and synthetic projects. The existing `waiting` and `inbox` suites must stay green; cases there that assert the old facts wording or the `fixed` judge's kind are updated, not removed. No new live Herdr check: no Herdr method is added. The input box reading is checked on the installed Claude Code during dogfooding (R8).

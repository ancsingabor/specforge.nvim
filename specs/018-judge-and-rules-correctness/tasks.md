---
description: "Task list for 018: judge and rules correctness"
---

# Tasks: Judge and Rules Correctness

**Input**: Design documents from `specs/018-judge-and-rules-correctness/`: [plan](plan.md), [spec](spec.md), [research](research.md), [data model](data-model.md), [judge contract](contracts/judge.md), [rules contract](contracts/rules.md), [validation guide](quickstart.md).

**Tests**: the new offline suite `tests/judge_rules.lua` (cases J1–J16 of quickstart.md) is the boundary check Constitution VI and VIII require. Each story's cases are written in that story's phase, after its code. Existing suites (`observer`, `reader`, `agents`, `workspaces`, `inbox`, `waiting`, `usage`, `sync`, `start_any`) must stay green; where they assert wording this slice changes, the assertion is updated, never removed.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no unfinished dependency).
- **[Story]**: US1 to US6, as in spec.md.

---

## Phase 1: Setup

- [X] T001 Create `tests/judge_rules.lua`, modelled on the head of `tests/waiting.lua` (lines 1–60 and its scripted dialogs `answer`, `ESC`, `DEF`, `UI.prompts`, notice capture): a header comment (Feature 018, cases J1–J16 of `specs/018-judge-and-rules-correctness/quickstart.md`, run with `nvim --headless --clean -l tests/judge_rules.lua`; the real Herdr, real model providers and the maintainer's state are never reached); isolated `HOME`, `XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`, `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` under a short `/tmp/sfj-XXXXXX` folder, set **before** any SpecForge module loads; `vim.g.specforge = { watch = false }`; `local T = dofile(ROOT .. '/tests/support.lua')`; `local FJ = require('tests.fixtures.fake_judge')`. Add a fixture builder `make_proj(name)` that uses `T.make_checkout` to create a registered Spec Kit repository with features `001-done` (`tasks.md` with 8 checked `- [x] T00n …` lines), `002-progress` (3 checked, 5 unchecked, first unchecked `- [ ] T004 Add the counter`), `003-notasks` (`spec.md` and `plan.md` only), `004-empty` (`tasks.md` with a heading and no task line), and a helper `judge_on(path, mode, judge)` that sets `vim.g.specforge.judge.projects[path] = { mode = mode, judge = judge or 'tests.fixtures.fake_judge' }`. End with a summary line and a nonzero exit on any failed assertion, as the other suites do. Leave a placeholder `-- cases` section.
- [X] T002 In `tests/offline.sh`, add `sandbox-exec -p "$profile" nvim --headless --clean -l tests/judge_rules.lua || status=$?` after the `start_any` line, and add Feature 018 (judge_rules: judge and rules correctness) to the header comment's list of suites.

---

## Phase 2: Foundational (shared by every story)

**⚠️** US1–US6 depend on this phase.

- [X] T003 In `lua/specforge/policy.lua`, extend `stored_facts(f)` to also keep `tasks` and `input_box` (data-model.md, "Task facts": `tasks` = `{state, done, total, reason?}`, `input_box` = `'empty' | 'text' | 'unknown'`), and extend `M.build_input` so `facts` carries `tasks = M.tasks_text(facts)` and `input_box = facts.input_box or 'unknown'` (contracts/judge.md, "Judge input"). Add `M.tasks_text(facts)` as a stub returning `nil` when `facts.tasks` is nil (filled in T005). A stored decision written before 018 (no `tasks`) must render exactly as before.
- [X] T004 [P] In `lua/specforge/audit.lua`, add the reason texts `plan_no_tasks_file = 'there is no tasks.md yet'` and `plan_all_done = 'every task in tasks.md is done'` to `M.REASON_TEXT` (contracts/judge.md, "Reason texts"), next to `plan_no_task`.

**Checkpoint**: `sh tests/offline.sh` still green; nothing uses the new fields yet.

---

## Phase 3: User Story 1 — Facts tell the task state apart (P1) 🎯 MVP

**Goal**: the facts line and the judge prompt distinguish no feature folder yet, no `tasks.md`, no tasks, N/M done, all done, and unreadable (P11, D2).

**Independent test**: J1–J3 (quickstart.md).

- [X] T005 [US1] In `lua/specforge/observer.lua` (research R1; data-model.md, "Task facts"):
  - add pure `M.task_counts(raw)` → `done, total`, counting lines matching `^%s*[-*] %[[ xX]%]` (the `next_task` pattern; `[x]`/`[X]` done, `[ ]` open);
  - in `M.feature_facts`: when `specs/` or `specs/<id>/` resolves with kind `absent`, `lstat` the literal path (`uv.fs_lstat` through `afs`); no entry at all → return facts `{feature = feature_id, workspace = checkout, tasks = {state = 'no_folder'}}` (not an error, D2); an entry that exists (a broken link) → the error as today. For that, `read_feature` must return the `kind` from `list_dir` alongside `error`;
  - after the feature folder is read: `tasks.md` absent (`resolve_within` kind `absent`) → `tasks = {state = 'no_file'}`; present but not a file, larger than `M.MAX_TASKS_BYTES`, or unreadable → `tasks = {state = 'unreadable', reason = <short reason, e.g. 'larger than 1 MiB'>}`; read → on the main loop, `done, total = M.task_counts(raw)` and `state = total == 0 and 'empty' or (done == total and 'done' or 'progress')`, with `done` and `total` set (FR-001, FR-002, FR-003). `next_task` keeps its meaning. Validation from the data model: `progress` implies `next_task ~= nil`; `done` and `empty` imply `next_task == nil`.
- [X] T006 [US1] In `lua/specforge/policy.lua`, implement `M.tasks_text(facts)` from `facts.tasks` exactly as data-model.md's table: `no feature folder yet`, `no tasks.md yet`, `tasks.md has no tasks`, `N/M done`, `all M done (M/M)`, `tasks.md could not be read (<reason>)`. Rewrite `facts_line(f)` (contracts/judge.md, "Facts line"): `facts: no feature folder yet` for `no_folder`; otherwise `facts: phase <phase> · tasks <tasks_text>` plus ` · next task <id text>` for `progress`; with no `tasks` (an old record) keep today's text. The input-box part is added in US6. Remove the old `none (tasks.md has no unchecked task)` path for facts that have `tasks`.
- [X] T007 [US1] In `lua/specforge/policy.lua` `M.decide`, for a plan rule with `facts.next_task == nil`: return `ask('plan_no_tasks_file')` when `facts.tasks` state is `no_file` or `no_folder`, `ask('plan_all_done')` when `done`, otherwise `ask('plan_no_task')` (research R1). `plan_feature_unknown` stays first for `facts.feature == nil`. Note: a `no_folder` fact has `feature` set, so it reaches the plan checks.
- [X] T008 [P] [US1] In `lua/specforge/provider.lua` `M.judge_prompt`, build the facts block as contracts/judge.md shows: `feature: …`, `phase: …`, `tasks: <input.facts.tasks or 'unknown'>`, `next task: <… or 'none'>` (FR-004). Keep the untrusted-data block and marker. (The kind instruction changes in T027; the `input box:` line and its instruction are added in T035.)
- [X] T009 [US1] Update assertions in `tests/waiting.lua` that the new texts change (for example line 898's `plan_no_task` case if its feature has no `tasks.md` or all tasks done — then expect `plan_no_tasks_file` / `plan_all_done` and their texts, and line 968's notice accordingly). Run `nvim --headless --clean -l tests/waiting.lua` until green.
- [X] T010 [US1] In `tests/judge_rules.lua`, add cases J1–J3 (quickstart.md): **J1** a waiting item (fake waiting agent from `tests/support.lua`, screen ending `Shall I continue?`) on each of `001`–`004` and on a branch `005-new` worktree with no `specs/005-new/`; assert the details' facts lines contain `all 8 done (8/8)`, `3/8 done` and `next task T004 Add the counter`, `no tasks.md yet`, `tasks.md has no tasks`, `no feature folder yet`; assert `FJ.calls[i].facts.tasks` are those five texts and pairwise different; no line contains `could not be read`. **J2** replace `specs/002-progress` with a symbolic link to a missing path: facts `could not be read (…broken link…)`; write a `tasks.md` of 1 MiB + 1 byte in `001-done`: `tasks.md could not be read (…)`. **J3** script the fake judge to name `S1` on `003` and on `001` (show mode): the decisions are `asked` with reasons `there is no tasks.md yet` and `every task in tasks.md is done`.

**Checkpoint**: J1–J3 pass; `waiting` green.

---

## Phase 4: User Story 2 — A saved rule deals with the item it came from (P1)

**Goal**: after `m` saves a rule, `Send '<reply>' to <agent> now?` sends through the developer-reply path or holds the item; rule changes re-judge covered waiting items once (P16; clarifications 1 and 4).

**Independent test**: J4–J10 (quickstart.md).

- [X] T011 [US2] In `lua/specforge/audit.lua` `M.history`, make `decided[completion]` keep the **last** `decision` record of a turn (`h.decided[c] = (h.decided[c] == true) and true or r` for decision records); a judge `authorized`/`refused` record still sets `true` (research R3; data-model.md, "Audit records"). Update the function's comment.
- [X] T012 [US2] In `lua/specforge/rules.lua`, add the change signal (research R3; contracts/rules.md, "Module"):
  - `local listeners = {}`; `M.on_change(fn)` appends; `local function signal(list_key, info)` calls each with `pcall`;
  - a per-file signature `{size, mtime_sec, mtime_nsec, hash = vim.fn.sha256(content)}` kept in `R.sigs[file]`, and `R.keys[file] = list_key`;
  - `record()` returns the audit record id as its second value; `save`, `update`, `delete` call `signal(list_key, {rule_record = id, source = 'local'})` after a successful `write`, after updating the file's signature;
  - `M.watch()`: `uv.new_fs_event()` on `M.dir()` (create the folder `0700` first if missing), 200 ms debounce timer; on fire, scan `*.json` in the folder, and for each file whose signature differs from `R.sigs`, read its `project` field (`'shared'` or a path; for a deleted file use `R.keys[file]`), update the signature and `signal(key, {rule_record = nil, source = 'watch'})`. Seed `R.sigs` for every file when the watch starts. `M.unwatch()` closes the handle and the timer. `M._reset()` also clears listeners, signatures and keys.
- [X] T013 [US2] In `lua/specforge/inbox.lua` `M.update(views, placement, opts)` (the one entry point both the dashboard and `specforge.watch` feed), on the first call of a session (`if not I.rules_watching then … end`): set `I.rules_watching = true`, call `rules.watch()` and register one listener `rules.on_change(function(key, info) require('specforge.policy').rules_changed(key, info) end)`. In `M.stop()`: `rules.unwatch()`, clear the listener (`rules._listeners_clear()` or keep the returned handle and remove it) and set `I.rules_watching = false`, so a restart registers exactly one listener again.
- [X] T014 [US2] In `lua/specforge/policy.lua`, `M.judge_turn(it, lines, adapter_parse, cb, opts)`: with `opts and opts.rejudge`, skip the `history_of(it).decided[...]` check and set `it.rejudge_cause = opts.rejudge`; `record_decision` / `judge_table` put `rejudge = it.rejudge_cause` into the stored judge table (data model: `{cause = 'rule_change', list, rule_record}`), then clear `it.rejudge_cause`. Nothing else in `decide_item`, `decide` or `auto_send` changes (FR-010).
- [X] T015 [US2] In `lua/specforge/inbox.lua`, add `M.rejudge(it, cause)` (research R3): skip unless `I.items[it.key] == it`, `it.type == 'waiting'`, no `I.watches[it.pane_id]` for this key, not `I.sending`, `it.rejudge_hold ~= it.completion`, `not it.developer_replied`, and `judge_on(it)` returns the policy. If `it.decision == 'pending'`, set `it.rejudge_due = cause` and return. Otherwise keep `local prev, completion = it.decision, it.completion`, set `it.decision = 'pending'`, `changed()`, and read the pane once (`herdr.read_pane(it.pane_id, 'visible', …)`). **The turn is still the same** exactly when: the item is still listed (`I.items[it.key] == it`), `it.completion == completion` (the latest snapshot did not start a new turn), and `M.on_screen(it.wparse.question, lines)` holds (for an item listed from the judge's reading, too). If not, set `it.decision = prev`, `changed()` and return. Else compute `wp = M.safe_read_waiting(it.adapter, lines)` (source `'adapter'`) and call `policy.judge_turn(it, lines, wp, cb, {rejudge = cause})`; in `cb` apply the same result handling as `judge_rec` for a listed item (`ok` asking → keep or update `wparse`; `ok` not asking → restore `prev`, since the item's turn did not change; invalid, error or time-out → `policy.decide_item`, which asks), ending in `policy.decide_item(it, result)`. After that, if `it.rejudge_due`, take its cause, clear it, and call `M.rejudge(it, due_cause)` once more (edge case: at most once more, never in parallel). Make `judge_rec`'s callback honour `rejudge_due` the same way.
- [X] T016 [US2] In `lua/specforge/policy.lua`, add `M.rules_changed(list_key, info)` (clarification 4; contracts/rules.md, "Re-judge after a change"): for each item of `inbox.items()` with `type == 'waiting'`: covered when `list_key == 'shared'`, or `rules.key_for(M.list_main(it)) == list_key`. Let `cause = {cause = 'rule_change', list = list_key, rule_record = info and info.rule_record or vim.NIL}`. For a covered item with a save flow open (`it.learning`), store `it.rejudge_missed = cause` (the last missed change wins) and skip it; otherwise call `inbox.rejudge(it, cause)` (which itself skips items held by "Not now"). When at least one item is re-judged and the item's settings have `notify`, notify `Rules changed: judging N waiting item(s) again.`
- [X] T017 [US2] In `lua/specforge/inbox.lua` `send_reply`, copy `auth.rule` (`{list, id}`) onto the `authorized` record as `rec.rule` (data-model.md, "Audit records"; FR-007). Nothing else in the send path changes.
- [X] T018 [US2] In `lua/specforge/inbox.lua` `M.learn_selected`, implement the "Send now" flow (research R4; contracts/rules.md, "Send now"): before calling `rules.learn`, set `it.rejudge_hold = it.completion`, `it.learning = true`. In `on_done(rule)`: clear `it.learning`. With `rule == nil` (cancelled): clear `it.rejudge_hold`; if `it.rejudge_missed` (the stored cause from T016), clear it and call `M.rejudge(it, missed_cause)`, so the decision record names the list and `rule` record that really changed; then `on_done(nil)`. With a rule, and the item still listed (`M.alive(it)`), `type == 'waiting'`, not watched: `vim.ui.select({ 'Not now', 'Send' }, { prompt = cut_left("Send '" .. agents.sanitize(rule.reply) .. "' to " .. it.agent_name .. ' now?', M.PROMPT_MAX) })`. `Send` → check `M.herdr_state()` (refuse with `offline_reason()` as `accept_selected` does), then `send_reply(it, rule.reply, { by = 'developer', via = 'inbox', action = 'inbox.reply', rule = { list = rule.list, id = rule.id } }, done)`. `Not now`/nil → `done('not_now')`. The hold stays for this completion in every case (FR-008). The `t` offer (`offer_learning`) is unchanged. Pass the final outcome to the caller's `on_done` for tests.
- [X] T019 [US2] In `tests/judge_rules.lua`, add cases J4–J10 (quickstart.md): **J4** (run 10 times, each on a fresh waiting turn; SC-002) show mode, `m` on a waiting item, answers: kind `DEF`, reply `Go on.`, `No`, `This project`, then `Send`: one `authorized` record with `authorized_by = 'developer'`, `rule = {list = <proj key>, id = 'P1'}`, written before the `sent` record; the fake agent received `Go on.` once; no `decision` record for that completion after the save. **J5** (the Not now part run 10 times; SC-003) auto mode, fake judge scripted to name `P1` when it is in `input.rules`; `m`, save `P1`, `Not now`: no send, no new decision for this turn; the fake agent finishes a new turn with the same question: the judge replies with `P1` once. **J6** as J4, but before answering `Send` the fake agent starts a new turn: refused with the reason, `refused` record, nothing sent. **J7** two waiting items in `proj`, one in `proj2` (both judge on, show mode): `rules.update` on a `proj` rule → `FJ.calls` grows by 2, and the new decision records carry `rejudge.list = <proj key>` and `rejudge.rule_record` = the `rule` record's id; `rules.update` on `S1` → 3 more calls. **J8** fake judge `delay_ms = 500` for one item; three rule changes in 100 ms: that item gets at most one more call after the pending one ends, never two in flight (count concurrent calls in FJ). **J9** auto mode, history with 5 judge replies in a row: rule change → re-judged, `asked` with `consecutive_limit`, nothing sent; an item whose reply was just sent (watched) is not re-judged. **J8b** cancel `m` at the reply input while a `proj` rule is changed: then exactly one re-judge whose record has `rejudge.list = <proj key>` and that change's `rule_record`. **J10** start `rules.watch()`; a child `nvim --headless --clean` with the same `XDG_STATE_HOME` runs `require('specforge.rules').save('shared', {...})`; within 2 s the parent re-judges once; a local `rules.save` signals once (no second signal from the watch).

**Checkpoint**: J4–J10 pass; `waiting` and `inbox` green.

---

## Phase 5: User Story 3 — An item with an unknown project says so (P1)

**Goal**: `judge: off (project unknown)`, an explanation in `m`'s list question, and no stale mark after a lost placement (P15, D3).

**Independent test**: J11–J12 (quickstart.md).

- [X] T020 [P] [US3] In `lua/specforge/policy.lua`, add `M.judge_used()` → true when any entry of `vim.g.specforge.judge.projects` has a mode other than `off` (via `M.settings`). In `M.lines(it)`, for a waiting item with `it.project == nil` and `M.judge_used()`, return `{ 'judge: off (project unknown)' }` (FR-012; research R5). Leave the one-line suffix empty for it.
- [X] T021 [US3] In `lua/specforge/inbox.lua` `place_item(it, v, pl)`: before overwriting, compare `it.placed` (`{project, main}`) with `pl`; when the item had a placement and the new one differs (lost or moved), set `it.decision = nil`, `it.judge_mode = nil`, `it.rejudge_hold = nil`, `it.rejudge_due = nil` (FR-014; D3). Then set `it.placed = {project = pl.project, main = pl.main}`. A judge call still running for it is dropped by `decide_item`'s existing mode check.
- [X] T022 [US3] In `lua/specforge/rules.lua` `M.learn`, when `M.key_for(main)` is nil use the list prompt `Save to (project unknown: only the shared list, used in every project):` with the one option `All projects` (FR-013; contracts/rules.md, "Save flow" step 4). In `lua/specforge/inbox.lua` `_render_view`, show the `m save as rule` key for a waiting item also when `it.project == nil` and `policy.judge_used()`.
- [X] T023 [US3] In `tests/judge_rules.lua`, add cases J11–J12: **J11** a waiting fake agent whose folder is outside every registered project, with the judge on for `proj`: the details contain `judge: off (project unknown)`; `m` → the `Save to` prompt recorded in `UI.prompts` contains `project unknown: only the shared list` and offers only `All projects`; with `vim.g.specforge.judge = nil`, no judge line. **J12** a placed item in show mode with suffix `→ would ask`; unregister its worktree (`registry.remove`) and feed the next snapshot: the line has no `→` suffix, the details show `judge: off (project unknown)`, `FJ.calls` does not grow.

**Checkpoint**: J11–J12 pass.

---

## Phase 6: User Story 4 — The starter rule is protected and can be restored (P2)

**Goal**: `S1 (built-in)`, `Disable instead` on delete, `S` to restore (P17).

**Independent test**: J13 (quickstart.md).

- [X] T024 [US4] In `lua/specforge/rules.lua` (research R6; contracts/rules.md):
  - `M.is_builtin(r)`: `r.id == 'S1'` and `type(r.made) == 'table' and r.made.by == 'starter'` (list shared);
  - `rule_line(r)` shows `S1 (built-in)` for it; the header line lists `[S] restore starter`;
  - `M.delete_selected()`: for the built-in rule, `vim.ui.select({ 'Disable instead', 'Delete', 'Cancel' }, { prompt = 'S1 is the built-in starter rule. Disable it instead?' })`; `Disable instead` → `apply(row, { enabled = false })`; `Delete` → `M.delete`; other rules unchanged (`Delete P2?`);
  - `M.restore_starter()`: `load_for_change('shared')`; if any rule has id `S1` → `nil, 'present'`; else `rule = vim.deepcopy(M.STARTER)` with `made = { time = now(), by = 'starter' }`, `record('shared', 'restore', nil, rule)` first, insert at index 1, `write`, `signal('shared', …)`; `next` unchanged. Return `true`;
  - key `S` in `M.open_view`: `M.restore_starter()`; say `S1 restored.`, `S1 is already present.`, or `Starter not restored: <err>.`; `render()`.
- [X] T025 [US4] In `tests/judge_rules.lua`, add case J13: with no `shared.json`, open the rules view: S1's line contains `S1 (built-in)`; save a shared rule S2 and a project rule P1 and keep the bytes of the project file; `D` on S1 → `Disable instead`: S1 disabled; `D` → `Delete`: S1 gone; `S`: S1 back with `kind`, `reply`, `plan = true`, `enabled = true` equal to `rules.STARTER`, a `rule` audit record with `action = 'restore'`, S2 unchanged, the project file byte-for-byte equal, `next` unchanged; `S` again: `S1 is already present.`, no write (file mtime unchanged); edit S1's reply, `S`: still `already present`, the edit kept and S1 still `(built-in)`.

**Checkpoint**: J13 passes.

---

## Phase 7: User Story 5 — A general kind and an overlap warning (P2)

**Goal**: never the literal question as the kind; a kind-only suggestion on `m`; a local overlap warning showing both rules in full (P15; clarifications 2 and 3).

**Independent test**: J14–J15 (quickstart.md).

- [X] T026 [P] [US5] In `lua/specforge/judges/fixed.lua`, return `kind = nil` (it was the question's first line; contracts/judge.md, "`fixed`"). Update its header comment. Update any `tests/waiting.lua` assertion of the fixed judge's kind.
- [X] T027 [P] [US5] In `lua/specforge/provider.lua` `M.judge_prompt`, change the kind instruction to: when `waiting` is true, always give in `kind` a one-line general description of this sort of question (at most 200 characters), never the question itself; null when `waiting` is false (FR-021).
- [X] T028 [US5] In `lua/specforge/policy.lua`, add `M.ai_configured(it)` (research R2): true when `M.settings(it.project, it.main)` has mode `show`/`auto` and `judge == 'ai'`; or, when `it.project == nil`, when any project in `vim.g.specforge.judge.projects` has such settings. Add `M.suggest_kind(it, cb)`: if not `ai_configured`, `cb(nil)` at once; else read the pane once, build the input with `M.build_input(it, lines, wp, facts)` with `input.rules = {}`, run `M.run_judge(M.load_judge('ai'), input, settings.timeout_ms (15000 default), …)` and `cb(result.status == 'ok' and result.waiting and result.kind or nil)`. No decision, no `decision` record, nothing sent (contracts/judge.md, "Kind-only call"). The test may replace `M.JUDGES.ai` with the fake judge.
- [X] T029 [US5] In `lua/specforge/rules.lua` `M.learn`, never use `t.question` as the default kind (FR-020). With `t.kind` nil, default `''` and the prompt `Kind of question (e.g. asks whether to continue with the next task): `. In `lua/specforge/inbox.lua` `M.learn_selected`, when the decision has no `kind`, notify `Kind: suggesting…`, call `policy.suggest_kind(it, function(kind) … rules.learn(main, {kind = kind}, …) end)`; The kind input opens only after the call returns (or times out); if the item is no longer listed and waiting by then, the suggestion is dropped and the flow ends with `Item gone; no rule saved.` (spec edge case), and `rules.learn` is not called. Keep T018's hold set before the suggestion call.
- [X] T030 [US5] In `lua/specforge/rules.lua`, add pure `M.overlaps(kind, reply, list_key, except_id)` (research R7): words = lower-cased `%w+` runs of the kind (use `vim.fn.split(kind:lower(), '\\W\\+')` or a Lua `[%w\128-\255]+` match), minus `{a, an, the, to, of, and, or, is, it, this, that, whether, only, for, with, in, on}`; keep `not`, `no`, `never`. A rule overlaps when `shared >= 2 and shared / math.min(#a, #b) >= 0.6`, or `vim.trim(reply):lower() == vim.trim(r.reply):lower()`. Compare with enabled rules of `list_key` and, when `list_key ~= 'shared'`, of `shared`; skip `except_id`. Return the overlapping public rules.
- [X] T031 [US5] In `lua/specforge/rules.lua`, add the overlap step (contracts/rules.md, "Save flow" step 6): a helper `confirm_overlap(kind, reply, list_key, except_id, cb)`: with no overlaps `cb(true)`; else `vim.api.nvim_echo` the lines `New rule (<list>): <kind> → "<reply>"` and one `Overlaps <id> (<list>[, built-in]): <kind> → "<reply>"` per overlap, then `vim.ui.select({ 'Save anyway', 'Cancel' }, { prompt = 'This rule overlaps ' .. ids .. '. Save anyway?' })`. Call it in `learn` after `confirm_risky` (the list is known then), and in `M.edit_selected` after `confirm_risky` with `except_id = row.id` (FR-022).
- [X] T032 [US5] In `tests/judge_rules.lua`, add cases J14–J15: **J14** `m` on an item whose decision has `kind = 'asks whether to go on'`: the kind input's default is that text; an item with no kind and `M.JUDGES.ai` pointed at the fake judge returning `kind = 'asks to continue'`: a `Kind: suggesting…` notice, then the default is `asks to continue`, and the fake judge's input had `rules = {}`; the fake judge erroring: default `''` and the hint prompt; the judge off everywhere: no fake judge call, default `''`; the `fixed` judge's result has `kind == nil`; in no case does the default equal the question text. **J15** save project rule `Should I run the tests?` → `Yes.`, then `Should I not run the tests?` → `No.`: the echoed lines name `P1` with its full kind and reply and the new rule; `Cancel` saves nothing, `Save anyway` saves P2; a shared rule with reply `Yes, continue with the next task in tasks.md.` warns about S1 (`built-in`); `asks which colour to use` → no warning.

**Checkpoint**: J14–J15 pass; `waiting` green.

---

## Phase 8: User Story 6 — The judge trusts the adapter's reading of the input box (P2)

**Goal**: an optional adapter `input_box(screen)`, its reading in the facts and the judge prompt, and the instruction to trust it (P18).

**Independent test**: J16 (quickstart.md); SC-008 in dogfooding.

- [X] T033 [P] [US6] In `lua/specforge/adapters/claude.lua`, add `M.input_box(screen)` → `'empty' | 'text' | 'unknown'` (research R8; contracts/judge.md, "Adapter"): the same search as `start_ready` (bottom prompt within `M.BOTTOM` lines, a box line within 3 lines above); a numbered menu between box top and bottom → `'unknown'`; no prompt or no box → `'unknown'`; prompt content empty or `Try "…"` → `'empty'`; else `'text'`. Rewrite `M.start_ready(screen)` as `type(screen) == 'table' and not M.read(screen).understood and M.input_box(screen) == 'empty'`, keeping its 008 behaviour. Update the header comment.
- [X] T034 [US6] In `lua/specforge/policy.lua`, add `M.input_box(adapter, lines)`: `pcall(adapter.input_box, lines)` when it is a function; any result other than `'empty'`, `'text'`, `'unknown'` → `'unknown'` (FR-023, FR-026). In `M.judge_turn`, set `facts.input_box = M.input_box(it.adapter, lines)` before `build_input`; do the same in `M.suggest_kind`. In `facts_line`, append ` · input box <empty|text|unknown>` (contracts/judge.md, "Facts line"; FR-025).
- [X] T035 [US6] In `lua/specforge/provider.lua` `M.judge_prompt`, add the facts line `input box: empty (read by the agent's adapter)` / `has text (read by the agent's adapter)` / `unknown`, and the instruction (FR-024): "The facts give the input box as read by the agent's adapter. When it says empty or has text, trust it over your own reading of the screen: text above the input box has already been sent. When it says unknown, read the screen yourself."
- [X] T036 [US6] In `tests/judge_rules.lua`, add case J16: `claude.input_box` on five synthetic Claude Code screens shaped like those in `tests/inbox.lua`/`tests/waiting.lua` — an empty box under an earlier sent `> yes go on` message, typed text in the box, a `Try "…"` placeholder, a numbered menu, no box → `empty`, `text`, `empty`, `unknown`, `unknown`; `policy.input_box` with `generic` and with a custom adapter whose `input_box` raises → `unknown`; `start_ready` on the same five screens equals its pre-018 results (`true`, `false`, `true`, `false`, `false`); a judged waiting item with the `claude` adapter: `FJ.calls[n].facts.input_box == 'empty'`, the details' facts line ends with `input box empty`, and `provider.judge_prompt(FJ.calls[n])` contains `input box: empty (read by the agent's adapter)` and `trust it over your own reading of the screen`.

**Checkpoint**: J16 passes; `inbox` and `waiting` green.

---

## Phase 9: Polish & cross-cutting

- [X] T037 [P] In `README.md`, add one paragraph to the judge section: the facts' task states; after `m`, `Send '<reply>' … now?`; rule changes re-judge waiting items; `judge: off (project unknown)`; `S1 (built-in)` and `S` to restore it in the rules view; the overlap warning; the adapter's input box reading (claude preset; other adapters report unknown).
- [X] T038 [P] Update the module header comments of `lua/specforge/policy.lua`, `lua/specforge/rules.lua` and `lua/specforge/inbox.lua` to mention Feature 018 (re-judge on rule changes, Send now, starter restore, input box fact), as earlier features did.
- [X] T039 Run `sh tests/offline.sh` and `tests/herdr_live.sh` (no new live case; must stay green). Fix regressions.
- [X] T040 Create `specs/018-judge-and-rules-correctness/verification.md` modelled on `specs/017-start-work-on-any-feature/verification.md`: the tested commit, a table mapping FR-001–FR-026 and SC-001–SC-010 to J1–J16 and dogfooding, the best-effort parts with their stated limits (spec Assumptions), and a Dogfooding section with the three maintainer checks of quickstart.md (input box on the installed Claude Code, the P18 case, a rule saved with `m` and `Send`) left for the maintainer to fill in.

---

## Dependencies & execution order

- **Setup (T001–T002)** → **Foundational (T003–T004)** → stories.
- **US1 (T005–T010)**: needs T003. MVP.
- **US2 (T011–T019)**: needs T003. Independent of US1 in code; J5's "next turn uses the rule" is clearer with US1 done.
- **US3 (T020–T023)**: independent; T021 touches `place_item`, which T015 does not, but both are in `inbox.lua` (do them in sequence).
- **US4 (T024–T025)**: needs T012's `signal` and `record` returning an id (so after T012).
- **US5 (T026–T032)**: T029 builds on T018 (`learn_selected`); T031 after T024 (shows `built-in`).
- **US6 (T033–T036)**: needs T003; T034 touches `judge_turn` after T014.
- **Polish (T037–T040)** last.

Files touched by several stories (`policy.lua`, `inbox.lua`, `rules.lua`, `provider.lua`, `tests/judge_rules.lua`) mean stories run in sequence in one worktree: US1 → US2 → US3 → US4 → US5 → US6.

## Parallel opportunities

- T004 with T003 (different files).
- US1: T008 (`provider.lua`) alongside T005–T007.
- US3: T020 (`policy.lua`) alongside T021 (`inbox.lua`).
- US5: T026 (`fixed.lua`) and T027 (`provider.lua`) alongside T028–T030.
- US6: T033 (`claude.lua`) alongside T034.
- Polish: T037 and T038.

## Implementation strategy

1. **MVP**: Setup, Foundational, US1. The facts are truthful (P11, D2): useful on its own, since the judge and the developer read them.
2. **Then US2 and US3** (the other P1 stories): the saved rule answers its item, rule changes re-judge, unknown projects say so (P16, P15 part, D3).
3. **Then US4–US6** (P2): starter protection, kind and overlap, input box fact.
4. Run `tests/offline.sh` after each story's checkpoint. Two reviews at most (constitution VI), then the maintainer's dogfooding (SC-008, SC-010).

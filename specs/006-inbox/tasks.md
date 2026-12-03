# Tasks: Human Inbox

Implement against these documents:
- [spec.md](spec.md) and [plan.md](plan.md)
- [research.md](research.md) and the [data model](data-model.md)
- the [Herdr contract](contracts/herdr.md), the [adapter contract](contracts/adapter.md) and the [dashboard and inbox view](contracts/dashboard.md)
- the [validation guide](quickstart.md).

Paths are relative to the repository root. Run with Neovim 0.12.2 on macOS.

**Rules for tests:**
- **Isolation:** never connect to the maintainer's Herdr session or use their state folder. Use the fake server from `tests/support.lua` with an isolated `XDG_STATE_HOME`, or the isolated server of `tests/herdr_live.sh`. Screens are synthetic. No real agent output is committed.
- **Suites:** after every task, `tests/observer.lua`, `tests/reader.lua`, `tests/agents.lua`, `tests/workspaces.lua` and (once T001 exists) `tests/inbox.lua` must pass. Run each with `nvim --headless --clean -l <file>`.
- **Lean testing:** the cases are I1–I9 and A1 from the quickstart, plus Q-live-006, and nothing more.

**Parallel work:** a [P] task may run alongside other [P] tasks of the same phase once its prerequisites are complete.

## Phase 1 — Setup

- [X] T001 Create `tests/inbox.lua`, which loads `tests/support.lua` with `dofile`, sets the isolated `XDG_STATE_HOME`, `HERDR_SOCKET_PATH` and `HERDR_PANE_ID` before any `require('specforge.…')`, and has an empty case list. Add it to `tests/offline.sh` after the workspaces suite, and update that file's header comment.
- [X] T002 [P] Extend `fake_herdr` in `tests/support.lua` with two handlers ([Herdr contract](contracts/herdr.md)):
  - **`pane.read`:** returns `{type="pane_read", read={pane_id, workspace_id, tab_id, source, format="text", text, revision=0, truncated=false}}`. The text comes from `opts.screens[pane_id][source]`, falling back to the `visible` screen. A pane missing from the snapshot gives `pane_not_found`.
  - **`pane.send_input`:** appends `{text, keys}` to `server.inputs[pane_id]` and returns `{type="ok"}`. A missing pane gives `pane_not_found`. A key outside Herdr's set gives `invalid_key`. `fail_once('pane.send_input', code)` works as for the 005 actions.
  - **Hooks for tests:** `set_screen(pane_id, source, text)` and `on_input(pane_id, fn)`, so a test can unblock the agent, bump `state_change_seq` or change the screen when input arrives.
- [X] T003 [P] Create `tests/fixtures/fake_agent.sh` (executable, POSIX `sh`). It reports `working` and then `blocked` through `herdr pane report-agent "$HERDR_PANE_ID" --source sfprobe --agent fakeagent`, prints `Do you want to proceed? [y/n]` and `> `, reads one line, prints `GOT:[<line>]`, reports `idle`, and sleeps 30 s ([research](research.md), introduction).

## Phase 2 — Foundations (block every user story)

- [X] T004 Extend `lua/specforge/herdr.lua`:
  - **`pane.read`:** add it to `ALLOWED`. Add `validate_pane_read(r)`: `r.type == "pane_read"`, `r.read.text` is a string and `r.read.truncated` is a boolean. Otherwise the result is invalid.
  - **`pane.send_input`:** add it to `ACTIONS`, with `ACTION_RESULTS['pane.send_input'] = 'ok'`.
  - **Helpers:** add `read_pane(pane_id, source, lines, cb)`, which calls `request('pane.read', {pane_id, source, lines, format='text', strip_ansi=true})` and passes `cb(err, text)`.
  - **Snapshot validation:** extend `validate_snapshot` with the optional fields:
    - `panes[].terminal_id`: a string;
    - `panes[].agent_session`: a table with a string `value`, or nil;
    - `agents[].state_change_seq`: an integer.

    A wrong type returns the field path, as for the existing fields.
  - **Header comment:** mention the 006 contract.
- [X] T005 [P] In `lua/specforge/agents.lua`, add to each agent view (not to `ended` views): `terminal_id`, `kind` (sanitized `p.agent`), `session` (`p.agent_session.value` or nil), and `seq` (the matching `agents[].state_change_seq`, or 0). Add `blocked_label` (sanitized `state_labels.blocked`, or nil). Existing fields and the sorting are unchanged.
- [X] T006 [P] Create `lua/specforge/audit.lua` (writing only) ([research](research.md) R7, R9; [data model](data-model.md#audit-entry)):
  - **`dir()`:** `stdpath('state') .. '/specforge/audit'`, created with mode `0700`.
  - **`file_for(project_path)`:** `<dir>/<registry.key(project_path)>.jsonl`, or `<dir>/unregistered.jsonl` when `project_path` is nil.
  - **`clean(s)`:** remove escape sequences (CSI, OSC, any `\27.`) and control characters, keeping `\n` as a line break.
  - **`mask(s)`:** replace each R9 pattern with `[masked]`:
    - the prefixes `sk-`, `ghp_`, `gho_`, `ghs_`, `github_pat_`, `glpat-`, `xox[abpr]-`, `AKIA`, `AIza`, followed by their token characters;
    - `eyJ….eyJ…` JWT-like strings;
    - `-----BEGIN … KEY-----` … `-----END … KEY-----` blocks;
    - the value in `key=value` or `key: value` where the key contains `password`, `passwd`, `secret`, `token`, `api_key` or `apikey` (any case);
    - any run of ≥ 32 characters of `[A-Za-z0-9+/_=-]` that contains both a letter and a digit.
  - **`fit(question, choices)`:** clean and mask, then cut so that "`question` and `choices` together are at most 500 characters". Cut the question first, then the choice labels from the last one. Returns `question`, `choices`, `shortened`.
  - **`append(project_path, record)`:** adds `v=1` and `time` (ISO 8601 UTC). Opens the file with `O_WRONLY|O_APPEND|O_CREAT`, mode `0600`, writes one `vim.json.encode` line, then `fs_fsync` and `fs_close`. Returns `true`, or `nil, reason`.
  - **`new_id()`:** 16 random hex digits.
  - **No deletion:** the module has no function that deletes, truncates or rewrites a file.
- [X] T007 Create the adapter loader in `lua/specforge/inbox.lua` (module skeleton) ([adapter contract](contracts/adapter.md); [research](research.md) R4, R6):
  - **`adapter_for(kind)`:** look up `vim.g.specforge.inbox.adapters`, merged over the defaults `{ claude = 'claude' }`.
    - `false` or no entry gives `generic`.
    - A preset name (`claude`, `line`, `generic`) gives `require('specforge.adapters.<name>')`.
    - Any other string is required as a module.
    - A failed `pcall(require)`, or a table without `name`, `read` and `deliver` functions, gives `generic` with a reason.
  - **`safe_read(adapter, lines)`:** `pcall`s `read`. An error or a result of the wrong shape becomes `{understood=false}` with the reason. Choices are cut to 9. Question and labels are sanitized for display with `agents.sanitize` per line.
  - **`check_steps(steps)`:**
    - at most 4 steps;
    - each `text` has no `%c` characters and is at most 2,000 characters;
    - each key is in `{Enter, Esc, Tab, Up, Down, Left, Right, Space, Backspace}`, a single digit or a single letter.

    Returns `true`, or `nil, 'adapter produced unsafe input'`.
  - **`fingerprint(parse)`:** `vim.fn.sha256` of the question plus the choice labels joined with `\n`, whitespace collapsed.
  - **`config()`:** `confirm_ms` (default 10000) and `context_lines` (default 40).
- [X] T008 [P] Create `lua/specforge/adapters/generic.lua`: `read` returns `{understood=false, question='', choices={}, free_text=false}`, and `deliver` returns `nil, 'not supported'`.

**Checkpoint:** the suites pass. `herdr.request('pane.send_input', …)` still raises, as it is an action method.

## Phase 3 — User Story 1: See every waiting agent in one list (P1) 🎯 MVP

**Goal:** a live list of every blocked agent, with its question, in the dashboard section and the inbox view.

**Independent test:** I1, I2, A1, and the display parts of I6 and I9.

- [X] T009 [P] [US1] Create `lua/specforge/adapters/line.lua` ([adapter contract](contracts/adapter.md)):
  - **`read`:** take the last non-empty screen line as the input line. The question is up to 3 non-empty lines above it, or the text before the input marker on the same line. `[y/n]`, `(y/N)` and `(yes/no)` in the question give choices `{label='yes', id='y'}` and `{label='no', id='n'}`. `free_text = {multiline=false}`. A screen with no non-empty line gives `understood=false`.
  - **`deliver`:** a choice gives `{{text=<id>, keys={'Enter'}}}`, and a text gives `{{text=<text>, keys={'Enter'}}}`.
- [X] T010 [P] [US1] Create `lua/specforge/adapters/claude.lua`, best-effort ([research](research.md) R4):
  - **`read`:**
    - Find the last block of lines matching `^%s*[❯>]?%s*(%d)%.%s+(.+)$` near the bottom of the screen. Its choices are `{label, id=<digit>}`.
    - The question is the non-empty lines above that block, up to the previous blank line or box border, at most 6 lines, with box characters (`│╭╮╰╯─`) removed.
    - `free_text` is `{multiline=false}` only when a label matches `[Tt]ype something` or `^[Oo]ther`. Otherwise it is false.
    - No numbered block, or no question line, gives `understood=false`.
  - **`deliver`:**
    - A choice gives `{{keys={<id>}}}`.
    - A text gives `{{keys={<id of the type-something option>}}, {text=<text>}, {keys={'Enter'}}}`.
    - Mark the Enter-after-number question as `-- R4: confirm in dogfooding (T032)`.
- [X] T011 [US1] In `lua/specforge/inbox.lua`, build items from the agent views ([data model](data-model.md#inbox-item)):
  - **`update(views, placement)`:**
    - For each view with `state == 'blocked'`, compute the episode key `pane_id|terminal_id|kind|session|seq`.
    - Keep `first_seen` per key with `vim.uv.now()`.
    - Drop items whose key is gone.
    - Clear `skipped` when an item's key or fingerprint changes.
  - **Item fields:** `project`, `feature` (the 004 placement, or "feature unknown") and `agent_name`.
  - **Re-reading:** run a 1-second `vim.uv` timer while the dashboard is open and at least one item exists. Stop it when there are no items or the dashboard closes. On each tick, re-read the `visible` screen of each blocked item and recompute `parse` and `fingerprint`. Herdr sends no event when only the screen changes, so the timer, not `update`, drives this. A follow-up question that keeps the agent blocked (same `seq`) then refreshes the item and clears `skipped` within 2 s, as FR-008 requires.
  - **Parsing:** a new episode starts one `herdr.read_pane(pane_id, 'visible')`, then `safe_read` with the item's adapter, then stores `parse` and `fingerprint`. A read error gives `parse = {understood=false}` with the notice "question could not be read". For `generic`, the question shown is `blocked_label` when set.
  - **`items()`:** not-skipped first, then skipped; within each, the oldest `first_seen` first, then the pane ID.
  - **`on_change(fn)`:** a callback for redraws.
- [X] T012 [US1] In `lua/specforge/dashboard.lua`:
  - Call `inbox.update` from `rebuild_agents`.
  - Render the `Inbox (N)` section above the projects only while Herdr is live and N > 0 ([dashboard contract](contracts/dashboard.md)). Each line is `! <agent> · <feature> · <age> · <start of question>`, or `~` for skipped items, cut to the window width. `(question could not be read)` is used when not understood.
  - `<CR>` on an inbox line opens the inbox view on that item.
  - `i` anywhere opens the inbox view.
  - Format ages as `40s`, `4m` or `2h`.
- [X] T013 [US1] In `lua/specforge/inbox.lua`, create the inbox view `specforge://inbox` (`nofile`, unmodifiable, like the 004 read-only buffers):
  - **Window:** open it in a horizontal split below the dashboard window, never in the dashboard's own window, because the dashboard buffer is `bufhidden=wipe` and its `BufWipeout` stops Herdr. Reuse the window if the view is already open. In `lua/specforge/dashboard.lua`'s `BufWipeout` handler, also close the inbox and audit views ([dashboard contract](contracts/dashboard.md#where-the-views-open)).
  - **List:** the items, with the selected one marked `>`.
  - **Details:**
    - the question labelled `reported by the agent, adapter: <name>`;
    - the numbered choices;
    - the key hint;
    - `Recent output (not stored)`, from `herdr.read_pane(pane_id, 'recent', context_lines)`, read each time an item is selected, sanitized per line, and never written anywhere.
  - **Not understood:** show `(question could not be read — press f to answer in the pane)`.
  - **Empty:** `No agent is waiting.`
  - **Herdr unavailable:** 004's reason line (FR-014).
  - **Keys:** `j` and `k` select, and `q` closes. The view redraws through `on_change`.
- [X] T014 [US1] In `tests/inbox.lua`, add:
  - **A1:** the `claude` and `line` presets on synthetic screens:
    - a permission menu;
    - a multiple-choice question with a "Type something" option;
    - `[y/n]`;
    - a plain question;
    - a spinner line;
    - a screen with no question.
  - **I1:** two projects, three blocked agents (a `claude` screen, a `line`-mapped kind and an unknown kind), then one goes idle. Check every FR-001 field, the order, the removal within 2 s, and the dashboard section. Repeat the idle change with the inbox view open, and check that the dashboard buffer still exists and the view updates within 2 s (U1).
  - **I2:** opening each item shows the question, the choices and 40 context lines. Afterwards, no file under `XDG_STATE_HOME` contains a context line.
  - **I6 (display part):** an unknown kind, `adapters = {claude=false}`, and an adapter module that raises in `read`. Each shows only the fallback.
  - **I9:** Herdr not running. The inbox shows the reason, and the dashboard works as before.

**Checkpoint:** US1 is usable on its own. The developer sees every question and answers in the pane with `f` (004).

## Phase 4 — User Story 2: Answer an agent from the inbox (P1)

**Goal:** a confirmed answer reaches exactly that agent, with the fresh checks, the audit records and the delivery watch.

**Independent test:** I3, I4, I5, the unsafe-step part of I6, and the unwritable-folder part of I8.

- [X] T015 [US2] In `lua/specforge/inbox.lua`, add `answer(item, answer)`. Follow the data model's life cycle exactly ([research](research.md) R3, R6, R7):
  1. **Deliverability:** if `parse.understood` is false, show the fallback message and stop. If the answer is text and `free_text` is false, stop with "this agent takes no free text here". If the text contains `\n`, stop with "this agent takes one line".
  2. **Confirmation:** `vim.ui.select({'Send','Cancel'}, {prompt = 'Send to <agent>: <answer>?'})`. The prompt is cut from the left to fit, keeping the answer at the end. Anything but `Send` returns with nothing sent and nothing recorded.
  3. **Fresh checks:** take `herdr.fresh_snapshot`.
     - The pane is missing, or its agent is gone: `ended`.
     - Its `terminal_id`, `kind` or `session` differs: `replaced`.
     - Its state is not `blocked`, or `seq` differs: `not_blocked`.
     - Then `read_pane('visible')` and `safe_read`. A different fingerprint gives `question_changed`.
     - A snapshot or read error gives `herdr_unavailable`.
  4. **Refusal:** on any failed check, `audit.append` a `refused` record (all `authorized` fields plus `reason`), show the notice from the [dashboard contract](contracts/dashboard.md), refresh the item, and stop.
  5. **Steps:** call `deliver` under `pcall`, then `check_steps`. A failure is recorded as `refused` with reason `unsafe_input` or `adapter_error`.
  6. **Authorization:** `audit.append` an `authorized` record with these fields: `project`, `feature`, `agent={name,kind,pane_id,terminal_id,session,seq}`, `question`, `choices`, `shortened` (from `audit.fit`), `answer={kind,value}` with `value` masked, `authorized_by="developer"`, `via="inbox"` and `adapter`. If it fails, notify `Not sent: could not write the audit trail (<reason>).` and stop.
  7. **Sending:** `token = herdr.begin_action('inbox.answer')`, then `herdr.act('pane.send_input', {pane_id, text, keys}, token, …)` for each step in order. Stop at the first error, then `end_action(token)`.
  8. **Outcome:** `audit.append` a `sent` record with `steps_sent`, or `send_failed` with `steps_sent` and `error`. Show the notice. Never retry.
- [X] T016 [US2] In `lua/specforge/inbox.lua`, add the delivery watch ([research](research.md) R8):
  - After a `sent`, keep `{entry_id, key, deadline = now + confirm_ms}` on the item.
  - On each `update`, if that pane's episode key changed, or the pane is no longer `blocked`, append `confirmed`.
  - At the deadline, append `not_confirmed`, set the notice `<agent> may not have taken the answer — press f to open its pane.`, and keep the item.
  - A dashboard close cancels the timer and writes nothing.
- [X] T017 [US2] In the inbox view, map `1`–`9` to `answer(item, {kind='choice', id=choices[n].id})`. Map `t` to `vim.ui.input({prompt='Answer for <agent>: '})`, then `answer(item, {kind='text', text=input})`. Both only for the selected item. Show the item's `notice` under its details.
- [X] T018 [US2] In `tests/inbox.lua`, add:
  - **I3:** choice `2` and `y`; text `t`, the text, `<CR>`, `y`; then a cancel. Check the target pane's `server.inputs` equal the adapter's steps, every other pane's list is empty, the cancel sends and records nothing, and the keystroke counts are ≤ 3 plus the text. Run the choice answer and the text answer 10 times each, re-blocking the agent between runs, and check every run (SC-002 "10 of 10").
  - **I4:** between open and confirm, script in turn: unblocked; `seq` bumped; `terminal_id` changed; pane closed; another question on screen; server stopped. Each gives nothing sent, the right notice, and a `refused` record with its reason. A spinner-only screen change does send.
  - **I5:** with `confirm_ms = 300`, an agent that stays blocked gives `not_confirmed` and the notice with no resend. An agent that unblocks on input (`on_input`) gives `confirmed`.
  - **I6 (send part):** adapters returning `\n` in text, the key `F13`, or 5 steps. Each is refused with `unsafe_input` and sends nothing.
  - **I8 (unwritable part):** the audit folder made `0500`. Nothing is sent, and the notice names the audit trail.

**Checkpoint:** US1 and US2 together are the full P1 inbox.

## Phase 5 — User Story 3: Skip or jump to the pane (P2)

**Goal:** skipping keeps an item but moves it last. `f` focuses the pane.

**Independent test:** I7.

- [X] T019 [US3] In the inbox view, map `s` to toggle `skipped` on the selected item, re-sort and redraw. It sends nothing to the agent and writes nothing to the audit trail. Map `f` to Feature 004's `pane.focus` for the item's pane, the same code path as the dashboard's `f`, which changes only Herdr's focus.
- [X] T020 [US3] In `tests/inbox.lua`, add **I7**: `s` on the first of two items moves it last, marked `~` in the dashboard section. A new question on that agent shows unskipped, both with `seq` bumped and with a follow-up question on screen while `seq` stays the same. For the second case, change the screen only with `set_screen` and send no Herdr event, and check that the item refreshes within 2 s. `f` on the second sends only `pane.focus`, and `server.inputs` stays empty.

## Phase 6 — User Story 4: See what was decided (P2)

**Goal:** the audit trail can be viewed and filtered by project and feature.

**Independent test:** I8.

- [X] T021 [US4] In `lua/specforge/audit.lua`, add `entries(filter)`:
  - Read every `*.jsonl` file in `dir()`. Skip lines that are not valid JSON, counting them as `unreadable`.
  - Group the records by `id` into entries. Each entry's outcome is the last outcome record: `confirmed`, `not confirmed`, `sent`, `send failed: <error>`, `refused: <reason>`, or `outcome unknown` when only `authorized` exists.
  - Sort newest first.
  - `filter = {project=?, feature=?}` keeps only matching entries.
  - Return `entries`, `unreadable`.
- [X] T022 [US4] In `lua/specforge/audit.lua`, create the audit view `specforge://audit`, read-only, opened in a split below the dashboard as for T013 (reuse the window if open; closed with the dashboard):
  - **Header:** the filter and the unreadable count.
  - **Rows:** one per entry: `<local time>  <project> / <feature>  <agent>  "<question…>" → "<answer>"  <outcome>`, cut to the window width.
  - **Keys:** `p` cycles through the projects that have entries, `a` shows all, and `q` closes.
- [X] T023 [US4] In `lua/specforge/dashboard.lua`, map `L`: on a project row, open the audit view filtered to that project; on a feature row, to that project and feature; anywhere else, unfiltered. In the inbox view, map `L` to the unfiltered audit view.
- [X] T024 [US4] In `tests/inbox.lua`, add **I8**:
  - **Inputs:** screens with a fake `ghp_` token, `api_key=…`, a PEM block and an escape sequence; a 700-character question; a typed answer containing `sk-` plus 40 characters. Answer and refuse some items.
  - **Entries:** each sent or refused answer has exactly one entry with every [data model](data-model.md#audit-entry) field.
  - **Masking:** no secret or `\27` appears in any file under the audit folder.
  - **Cut:** the 700-character case is cut to ≤ 500 with `shortened = true`.
  - **Files:** the mode is `0600`.
  - **View:** filtering by project and by feature shows only matching rows, and a corrupt line is counted as unreadable.

## Phase 7 — Polish and cross-cutting

- [X] T025 [P] In `tests/herdr_live.lua`, add **Q-live-006** ([quickstart](quickstart.md)). In a new workspace, run `tests/fixtures/fake_agent.sh` with `pane.send_input {text=<abs path>, keys={'Enter'}}`, and wait for `blocked`. Check:
  - **Snapshot:** it has `terminal_id`, and `state_change_seq` as an integer.
  - **Read:** `pane.read` (`visible`) contains `Do you want to proceed?`.
  - **Refusals:** `agent.prompt` gives `agent_blocked`. `pane.send_keys` with `NoSuchKey` gives `invalid_key`, sent through a raw test-only request rather than the module. `pane.send_input` to `w99:p99` gives `pane_not_found`.
  - **Answer:** `pane.send_input {text='y', keys={'Enter'}}` gives `ok`. Then the screen shows `GOT:[y]`, the agent is `idle`, and `state_change_seq` has gone up.
- [X] T026 [P] Update `VISION.md` (plan, VISION.md):
  - Slice 006 becomes "Human Inbox": the inbox, answering and the audit trail, with messaging.
  - Add a following slice, "Decision Policy & Classifier", built on the inbox and audit trail.
  - Shift Evidence Hooks by one number.
  - Mark nothing as done.
- [X] T027 [P] In `lua/specforge/dashboard.lua`, add `[i] inbox  [L] audit` to the `HINTS` line (line 19), before `[q] close`. In the inbox view, show its own hint line with `[1-9] answer  [t] text  [s] skip  [f] pane  [L] audit  [q] close`.
- [X] T028 Create `specs/006-inbox/verification.md`, following the 005 layout:
  - the tested commit;
  - the suite results;
  - a table mapping each FR-001–FR-014 and SC-001–SC-007 to I1–I9, A1, Q-live-006 or dogfooding;
  - the stated limitations: the R3 send race, R4 recognition, and R9 masking;
  - empty sections for dogfooding, Review 1, Review 2 and the decision.
- [X] T029 Run `tests/offline.sh` and `tests/herdr_live.sh`, and record the results and the commit in `specs/006-inbox/verification.md`.
- [X] T030 Check that no file in the repository contains a real agent screen, and that `git grep -n -i "claude" -- lua/ ':!lua/specforge/provider.lua'` shows only the default mapping table in `lua/specforge/inbox.lua` and the preset `lua/specforge/adapters/claude.lua`. `provider.lua` is excluded because Feature 002 already uses `claude` there as a provider preset, which is allowed. This checks constitution VII and spec FR-007.
- [X] T031 Commit the work on branch `006-inbox`, with the message `feat(006): human inbox` and the attribution lines.
- [ ] T032 Dogfooding (SC-007), done by the maintainer, step by step as in the [quickstart](quickstart.md):
  - Confirm the `claude` preset's keys for a permission prompt and a multiple-choice question (R4). Adjust `lua/specforge/adapters/claude.lua` and its A1 fixtures if needed.
  - Record findings in `specs/006-inbox/verification.md`.

## Dependencies

- **Setup:** T001 comes first. T002 and T003 can run in parallel with it.
- **Foundations:** T004 → T007. T005, T006 and T008 run in parallel after T001. All of Phase 2 blocks the user stories.
- **US1:** T009 and T010 [P] → T011 → T012, T013 → T014.
- **US2:** needs US1's T011 and T013, and the foundation's T006. T015 → T016 → T017 → T018.
- **US3:** needs US1's T013. It is independent of US2.
- **US4:** T021 and T022 need only T006. T023 needs T022 and US1's T012. T024 needs US2's records.
- **Polish:** T025, T026 and T027 can run any time after Phase 2. T028 → T029 → T030 → T031 → T032.

## Parallel examples

- **Phase 2:** T005 (`agents.lua`), T006 (`audit.lua`) and T008 (`adapters/generic.lua`) together.
- **US1:** T009 (`adapters/line.lua`) and T010 (`adapters/claude.lua`) together.
- **After US1:** US3 (T019 and T020) alongside US2. T021 and T022 (the audit read side and view) alongside US2.
- **Polish:** T025, T026 and T027 together.

## Implementation strategy

1. **MVP:** Phases 1–3 (US1). Every waiting question is visible in one place, and the developer still answers in the pane with `f`. Stop and check I1, I2 and A1.
2. **Full P1:** add US2, answering with checks and the audit records. This is the slice's core value. Check I3–I6.
3. **P2:** add US3 and US4.
4. **Finish:** the polish phase, then dogfooding (T032), Review 1 and Review 2, at most (constitution VI).

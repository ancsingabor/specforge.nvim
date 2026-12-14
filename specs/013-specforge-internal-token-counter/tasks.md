---
description: "Tasks for Feature 013: SpecForge's internal token counter"
---

# Tasks: SpecForge's Internal Token Counter

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: included, lean. The quickstart defines scenarios V1–V18. They live mainly in a new `tests/usage.lua`, with small additions to `tests/reader.lua` and `tests/waiting.lua`. All suites run with `nvim --headless --clean -l tests/<suite>.lua` and under `tests/offline.sh`, with an isolated `XDG_STATE_HOME` and the fake provider only.

**Organization**: by user story.
- **US1:** recording.
- **US2:** the usage view.
- **US3:** the header line.
- **US4:** clearing.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (a different file, with no dependency on an incomplete task)
- **[Story]**: US1–US4

---

## Phase 1 — Setup

- [X] T001 [P] Extend `tests/fixtures/fake_provider.sh` with `SPECFORGE_FAKE_USAGE`: a JSON object, printed verbatim as a top-level `"usage"` field.
  - It goes in the `wrapped` wrapper, the `wrapped_error` wrapper and the bare `reply` object.
  - When the variable is unset, the output is byte-for-byte as today, so existing suites are unaffected (SC-006).
  - Document the variable in the script's header comment.
- [X] T002 [P] Create `tests/usage.lua`, following `tests/reader.lua`'s harness: `tests/support.lua`, a temporary `XDG_STATE_HOME` and the fake provider. Add `nvim --headless --clean -l tests/usage.lua` to `tests/offline.sh` and to its header comment.

---

## Phase 2 — Foundations (block every story)

- [X] T003 Add `M.usage_of(obj)` to `lua/specforge/provider.lua` (pure). It takes a decoded stdout object, wrapper or bare, and returns `{in=, out=, cr=, cw=}`:
  - The counts come from `obj.usage.input_tokens`, `output_tokens`, `cache_read_input_tokens` and `cache_creation_input_tokens`.
  - A count is kept only if it is a number, a whole number, and `>= 0` and `<= 2^53`. Otherwise it is nil (unknown, never 0).
  - Every other key in `usage`, including `iterations` and `cache_creation`, is ignored.
  - A missing or non-table `usage` returns `{}`.

  In `M.parse`, remove a top-level `usage` from a bare result before `M.validate`, so the judge's closed schema never sees it. Wrappers are unchanged. See `contracts/provider-usage.md` and research R2.
- [X] T004 Create `lua/specforge/usage.lua` with the data layer (data-model.md, research R3, R5):
  1. `M.file()` returns `stdpath('state')/specforge/usage/v1.jsonl`. It creates the folder with mode 0700 when missing.
  2. `M.append(rec)` encodes `{v=1, t=, project= (string or vim.NIL), kind=, outcome=, in=, out=, cr=, cw=}` as one line, leaving out unknown counts.
     - It writes the line with a single `uv.fs_write` on `uv.fs_open(path, O_WRONLY|O_APPEND|O_CREAT, 0600)`, as in `audit.lua` `append`.
     - It returns `true`, or `false, err`, and never raises (wrap it in `pcall`).
     - `kind` must be one of `"brief"`, `"word"`, `"passage"`, `"judge"`. `outcome` must be one of `"succeeded"`, `"timed out"`, `"failed"`, `"cancelled"`.
  3. `M.read()` reads incrementally, using a module cache `{offset, records, unreadable}`.
     - Stat the file. If it is missing or its size is below `offset`, reset the cache.
     - Read from `offset` to the last `\n` and decode each line.
     - Skip and count as unreadable any line that is not an object, has `v ~= 1`, has a non-integer `t`, has `kind` or `outcome` outside the lists, or has `project` that is neither a string nor null.
     - A token field that is not a whole number from 0 to 2^53 is read as unknown.
     - If the file exists but `fs_open` or `fs_read` fails, set `cache.error` to the reason, keep the last good records, and never raise (U1).
     - Return the cache.
  4. `M.totals(records, now)` returns `{today=, week=, all=}`. Each value is `{calls, by_outcome, ['in'], out, cr, cw, n_in, n_out, n_cr, n_cw, unknown, by_kind = {…}, by_project = {…}}`, with the same shape in each sub-table.
     - Token sums cover only the records where that count is known. `n_x` counts those records, so the display can tell "no call reported it" (`n_x == 0`, shown `—`) from a real 0 (C1, SC-003).
     - `unknown` counts records with at least one unknown count.
     - `today` is from local midnight of `now`. `week` is from local midnight 6 days earlier, computed with `os.time{year,month,day=d-6,hour=0}`. Days are counted by start time `t` (FR-015).
- [X] T005 [P] In `tests/usage.lua`, add unit cases for T003 and T004 (V9, V13, V14):
  - **V9:** `usage_of` with full, partial, `-1`, `"12"`, `1.5`, `usage = []` and absent usage. The malformed values give unknown, never 0.
  - **Round trip:** `append` then `read`, keeping unknown counts absent.
  - **V14:** a truncated line and a non-JSON line are counted as unreadable and the rest is unchanged.
  - **Incremental read:** a second `read` decodes only the lines appended since the first.
  - **Unreadable file (U1):** `chmod 000` the usage file. `read()` returns `error` set and does not raise. Restore the mode, and the next `read()` clears `error`.
  - **V13:** two `vim.system` headless Neovim processes each append 500 records at once, giving 1,000 readable records and 0 unreadable.

**Checkpoint:** `tests/usage.lua` passes, and the existing suites are unchanged.

---

## Phase 3 — User Story 1: every SpecForge model call is recorded (P1) 🎯 MVP

**Goal:** every provider call that started a process writes exactly one usage record at its end. The record has the right kind, project, outcome and counts, and no text from the call.

**Independent test:** quickstart V1–V8 and V10. Inspect `usage/v1.jsonl` directly.

- [X] T006 [US1] Record calls in `lua/specforge/provider.lua` `M.run(kind, prompt, cb, meta)`:
  1. Set `handle.started = os.time()` and `handle.project = meta and meta.project or nil`.
  2. Map the record kind: `brief→brief`, `explanation→word`, `passage→passage`, `judge→judge`.
  3. In the exit callback, decode stdout once and keep `handle.usage = M.usage_of(obj)` on every exit status. `M.parse` must still produce the same result and errors.
  4. `handle:cancel(reason)` sets the outcome to `'timed out'` when `reason == 'timed out'`, and to `'cancelled'` otherwise. The callback still receives `'cancelled'` as today.
  5. Set the outcome:
     - `timed out` when `handle.timed_out` is set, with no counts;
     - `succeeded` when there is a result and no error;
     - `failed` otherwise, with `handle.usage`.
  6. In `finish`'s scheduled function, before `cb`: only if `handle.proc` was set (a process started), call `require('specforge.usage').append{…}` inside `pcall`. On failure, write `audit.debug('usage record not written: ' .. err)`. Then call `cb` exactly as before (FR-007).

  No record is written on the early returns: no provider, `mkdtemp` failure, or `vim.system` failure (V8).
- [X] T007 [P] [US1] Pass the project from `lua/specforge/reader.lua`. At both `P.run(...)` calls (around lines 497 and 1013), pass `{ project = main_of(view.project) }`. `main_of(path)` returns `require('specforge.layout').load()[path].main_checkout` when that entry exists, and `path` otherwise (research R4).
- [X] T008 [P] [US1] Pass the project for the judge:
  - In `lua/specforge/policy.lua` `M.build_input`, set `input.project = it.main`. It is not part of the prompt, and `judge_prompt` ignores it.
  - In `lua/specforge/judges/ai.lua`, call `provider.run('judge', prompt, cb, { project = input.project })`.
  - In `M.run_judge`'s timer, call `handle:cancel('timed out')` instead of `handle:cancel()`.
- [X] T009 [US1] In `tests/usage.lua`, add cases that drive `provider.run` directly with the fake provider and read the file:
  - **V1:** `wrapped` with all four counts gives `brief`, `succeeded`, the project and the four counts.
  - **V2:** a bare `reply` with only `input_tokens` and `output_tokens` validates as before, and the record has `cr`/`cw` absent.
  - **V3:** a reply without usage gives `succeeded` and no counts.
  - **V4:** `sleep` past `provider_timeout_ms` gives `timed out`.
  - **V5:** `wrapped_error` with usage gives `failed` with counts; `fail` and `garbage` give `failed` without counts.
  - **Cancel:** `handle:cancel()` gives `cancelled`, and `handle:cancel('timed out')` gives `timed out`.
  - **V8:** `provider = {'/nonexistent'}` gives no record and the unchanged error.
  - **Judge kind:** a bare `judge` reply with `usage` still validates (the usage is stripped).
- [X] T010 [US1] Add the privacy probe **V10** (SC-002) to `tests/usage.lua`. Plant a distinct string in each of the prompt, the fake reply's text fields, stderr (`fail` mode) and a fake artifact path. Run every kind, then read every file under `stdpath('state')/specforge/usage` and assert that no planted string appears.
- [X] T011 [P] [US1] Add reader cases to `tests/reader.lua` (V1, V7):
  - A brief, a word explanation and a passage explanation each add one record of the matching kind, whose project is the test project's main checkout.
  - Showing the saved brief again adds no record.
  - Existing assertions stay unchanged (SC-006).
- [X] T012 [P] [US1] Add judge cases to `tests/waiting.lua` (V6):
  - With the AI judge in `show` mode, a judged turn adds one `judge` record with the item's `main` as project.
  - A judge `timeout_ms` shorter than the provider's gives a `timed out` judge record.
  - The fake provider's logged judge prompt does not contain the project path (N1).

  Existing assertions stay unchanged.

**Checkpoint:** US1 is complete. Records are correct for every kind and outcome, and the existing suites pass.

---

## Phase 4 — User Story 2: see the totals in Neovim (P1)

**Goal:** `:SpecForgeUsage` and dashboard `U` show today, the last 7 days and all time, with totals and per-kind and per-project tables. Unknown calls are shown wherever they affect a total.

**Independent test:** quickstart V11 and V12, on seeded records.

- [X] T013 [US2] Add `M.open()` and `M.render()` to `lua/specforge/usage.lua`: the read-only scratch buffer `specforge://usage`, opened in the current window like the audit view. Follow the layout in `contracts/usage-view.md`:
  - **First line:** "SpecForge's own calls only … not coding agents" (FR-014).
  - **Key line:** `r refresh · C clear all records · q close`.
  - **One block per period:** the date range, calls by outcome, the tokens line ending `unknown: N calls` when N > 0 (FR-009), and the `by kind` and `by project` tables.
  - **Rows:** rows with no calls are left out, a period with none says `no calls`, and `null` projects show as `no project`.
  - **Project names:** folder names, with the full path when two projects share a name.
  - **Numbers:** comma grouping. A token figure with `n_x == 0` shows `—`, never `0` (C1, SC-003). Export the formatter as `M.fmt_count(sum, n)` for the header.
  - **Read error:** when `cache.error` is set, show `Usage records could not be read: <reason>` (U1).
  - **Empty and unreadable:** an empty store shows only `No SpecForge model calls have been recorded yet.`, and unreadable lines add `N records could not be read and are not counted.`
  - **Keys:** `r` re-reads and re-renders, and `q` closes.
- [X] T014 [P] [US2] Add `:SpecForgeUsage` to `plugin/specforge.lua`, calling `require('specforge.usage').open()`. Use `nargs = 0` and the description 'Show the tokens SpecForge itself used'.
- [X] T015 [US2] In `lua/specforge/dashboard.lua`:
  - map `U` to `require('specforge.usage').open()` with the description 'Open SpecForge model usage';
  - add `U usage` to the key hints (`HINTS`);
  - add a line to the `?` legend.
- [X] T016 [US2] Add **V11** (SC-004) to `tests/usage.lua`. Seed records with a fixed `now`:
  - more than 8 days, 3 projects (two with the same folder name) and `null`;
  - every kind and every outcome, some with unknown counts;
  - one group where no call reported cache counts (C1);
  - one record that starts at 23:59:59 local time the day before `now`; it counts in `week` and `all`, not in `today` (G1).

  Assert `M.totals` against a hand-written table, and assert that the rendered buffer lines contain the expected figures, `unknown: N calls`, `no project`, the full paths of the same-named projects, and the FR-014 first line. Also assert that the group with no cache counts shows `—` and not `0` in those columns (C1), and check the empty-store message.
- [X] T017 [US2] Add **V12** (SC-005) to `tests/usage.lua`: write 73,000 seeded lines directly, reset the cache, and assert that `M.open()` (read, totals and render) completes in under 1,000 ms (`vim.uv.hrtime`).

**Checkpoint:** US2 is complete.

---

## Phase 5 — User Story 3: short summary in the dashboard header (P2)

**Goal:** one header line with today's calls, input and output tokens, and the number of unknown calls.

**Independent test:** quickstart V16, and the header figures equal the view's Today figures (V11 data).

- [X] T018 [US3] In `lua/specforge/dashboard.lua`, add the header line after the Herdr line (the `herdr_line_marks` block in the header section):
  - `SpecForge model calls today: N · in X · out Y`, plus ` · M with unknown tokens` when M > 0;
  - or `SpecForge model calls today: none`.

  Use `usage.totals(usage.read().records, os.time()).today`, and `usage.fmt_count(sum, n)` from T013, so a figure no call reported shows `—` (C1).
  - Wrap it in `pcall`. A failure, or `cache.error` being set, shows `SpecForge model calls today: unavailable`, and the dashboard still draws (I1, `contracts/usage-view.md`).
- [X] T019 [US3] Redraw after a record. In `lua/specforge/usage.lua`, `M.append` calls `M.on_change` if it is set, scheduled. The dashboard sets `usage.on_change` to its render while it is open, and clears it on close.
- [X] T020 [US3] Add **V16** to `tests/observer.lua`, which already opens the dashboard headless:
  - with the dashboard open, a fake provider call ends, and the header line changes from `none` to `1 · in … · out …` without a manual refresh;
  - with seeded V11 data, the header figures equal `totals.today`;
  - with two calls today and no usage reported, the header reads `2 · in — · out — · 2 with unknown tokens`, with no `0` (C1).

**Checkpoint:** US3 is complete.

---

## Phase 6 — User Story 4: clear the records (P3)

**Goal:** the developer deletes all records after a typed confirmation.

**Independent test:** quickstart V15.

- [X] T021 [US4] Add `M.clear(on_done)` to `lua/specforge/usage.lua`, and map `C` to it in the usage view.
  - It asks `Delete all N usage records? This cannot be undone. Type clear: ` through `vim.ui.input`.
  - Exactly `clear`: `os.remove(M.file())`, reset the cache, re-render the view, and call `on_change`.
  - Anything else or nil: `Usage records kept.`, with nothing changed.
- [X] T022 [US4] Add **V15** to `tests/usage.lua`, with a stubbed `vim.ui.input`:
  - `clear` deletes the file, and the view shows the empty message;
  - `nope` and nil leave the file byte-identical;
  - after clearing, a new call creates a fresh file with one record.

**Checkpoint:** all stories are complete.

---

## Phase 7 — Polish and cross-cutting

- [X] T023 [P] Update `VISION.md` (FR-016, V18):
  - insert `- 013: SpecForge's Internal Token Counter — counts the tokens of SpecForge's own model calls (brief, explanations, judge) by kind and project, locally, with unknown usage never shown as zero.`;
  - renumber Evidence Hooks & Completion Gate to 014.
- [X] T024 [P] Update `README.md`:
  - a short "Model usage" section: `:SpecForgeUsage`, dashboard `U`, the header line, where records live, what they never contain, and clearing with `C`;
  - in the provider configuration section, the optional `usage` field for custom commands, with the four keys and the rule that unknown is never zero.
- [X] T025 Run `tests/offline.sh` and every suite. All pass, and the existing suites' expectations are unmodified (SC-006, V17).
- [ ] T026 Dogfooding (SC-007), done with the maintainer:
  - use SpecForge with the claude preset for one session, with at least one brief, explanations and the judge in `show` mode;
  - compare one call's figures in the view with that call's `usage` output;
  - confirm the header matches Today.

  Record the results in `specs/013-specforge-internal-token-counter/verification.md`.
- [X] T027 Create `specs/013-specforge-internal-token-counter/verification.md`. Map FR-001–FR-016 and SC-001–SC-007 to their checks (V1–V18 and the tasks above), with each result and the tested commit (Constitution VI). Record analysis finding G2 (the record write and second stdout decode add under a millisecond per call; not measured) as a note for the maintainer. It is ready for Review 1.

---

## Dependencies

- **Phase 1** (T001, T002) → **Phase 2** (T003, T004, then T005) → the stories.
- **US1** (T006–T012) needs T003 and T004. T007 and T008 need T006's `meta` parameter.
- **US2** (T013–T017) needs T004 only. It can be built on seeded records in parallel with US1.
- **US3** (T018–T020) needs T004 and the formatter from T013. T020's live part needs T006.
- **US4** (T021, T022) needs T013 (the view).
- **Polish** comes after all stories. T023 and T024 can start any time.

## Parallel examples

- Phase 1: T001 ∥ T002.
- US1, after T006: T007 ∥ T008, then T011 ∥ T012 (different test files).
- After Phase 2: US1 (T006…) ∥ US2 (T013, T014).
- Polish: T023 ∥ T024.

## Implementation strategy

1. **MVP = Phases 1–3 (US1).** Every call is recorded correctly and privately. The file alone already answers "what did SpecForge spend".
2. Add US2, the view: the value the developer asked for.
3. Add US3, the header, then US4, clearing.
4. Polish, the offline run, dogfooding, then Review 1 and at most Review 2 (Constitution VI).

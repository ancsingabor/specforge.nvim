---
description: "Task list for 019: readable UI and in-app help"
---

# Tasks: Readable UI and In-App Help

**Input**: Design documents from `specs/019-readable-ui-and-help/`: [plan](plan.md), [spec](spec.md), [research](research.md), [UX design](design.md), [data model](data-model.md), [UI contract](contracts/ui.md), [judge sharing contract](contracts/judge-sharing.md), [validation guide](quickstart.md).

**Tests**: Constitution VI and VIII require boundary checks. They are the new offline suite `tests/readable.lua` (cases U1–U20 in quickstart.md) and the live case Q-live-019. Each story's cases are written in that story's phase, after its code. The existing suites (`observer`, `reader`, `agents`, `workspaces`, `inbox`, `waiting`, `usage`, `sync`, `start_any`, `judge_rules`) must stay green. Where they assert wording this slice changes, the assertion is updated, never removed (FR-032).

**Rules for every task**: marks come only from SpecForge's own layout, never from agent text (008 FR-010). No hex value outside `lua/specforge/ui.lua`. Question and judge lines are never cut (FR-031). Agent text shown is cleaned with `agents.sanitize` as today.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no unfinished dependency).
- **[Story]**: US1 to US8, as in spec.md.

---

## Phase 1: Setup

- [ ] T001 Create `tests/readable.lua`, modelled on the head of `tests/sync.lua`, lines 1–50:
  - A header comment: Feature 019, cases U1–U20 of `specs/019-readable-ui-and-help/quickstart.md`, run with `nvim --headless --clean -l tests/readable.lua`. The real Herdr, real model providers and the maintainer's state are never reached.
  - A short `/tmp/sfr-XXXXXX` folder. Isolated `HOME`, `XDG_STATE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME` and `HERDR_SOCKET_PATH`, with `HERDR_PANE_ID` unset, all set **before** any SpecForge module loads.
  - `vim.g.specforge = { watch = false }` and `vim.o.termguicolors = true`.
  - `local T = dofile(ROOT .. '/tests/support.lua')` and `local FJ = require('tests.fixtures.fake_judge')`.
  - Helpers:
    - `render_at(width, open_fn)`: opens the view in a window set to `width` columns and returns `lines, marks`.
    - `marks_of(buf)`: `nvim_buf_get_extmarks(buf, ui.NS, 0, -1, {details = true})`, flattened to `{line, col, end_col, hl_group, line_hl_group, virt_text}`.
    - `has_mark(marks, line, group)`.
    - `widths = {120, 60, 40}`.
  - Fixtures, built with `T.make_checkout`:
    - `proj`: judge `show` via `tests.fixtures.fake_judge`, features `001-done` and `003-clarify`, plus an unregistered worktree `020-help-tour`.
    - `proj2`: judge `auto`.
  - A fake Herdr snapshot builder: a workspace labelled `proj` with tab 1 (two panes) and tab 2 labelled `stats impl` (one pane with a `claude` agent).
  - A Claude-Code-shaped screen `CLARIFY`, ending: a `⏺` message with the heading `Question 1: Where does in-app help live?`, a 4-row options table, `Recommended: A …` and `You can reply with a letter …?`, then the input box. Above the message, two `⏺ Read …` tool lines.
  - End with the summary line, and exit nonzero on any failed assertion, like the other suites. Leave a `-- cases` placeholder.
- [ ] T002 In `tests/offline.sh`, add `sandbox-exec -p "$profile" nvim --headless --clean -l tests/readable.lua || status=$?` after the `judge_rules` line. Add "Feature 019 (readable: readable UI and in-app help)" to the header comment's list of suites.

---

## Phase 2: Foundational (shared by every story)

**⚠️** US1–US8 depend on this phase.

- [ ] T003 In `lua/specforge/ui.lua`, add the presets and the new groups (contracts/ui.md, "Named styles"; research R2):
  - A table `M.TOKENS = { dark = {...}, light = {...} }` with Herdr's `catppuccin` and `catppuccin-latte` values for `text`, `subtext0`, `overlay0`, `surface0`, `mauve`, `teal`, `blue`, `green`, `yellow`, `peach`, `red`. Dark values: `text #cdd6f4`, `subtext0 #a6adc8`, `overlay0 #6c7086`, `surface0 #313244`, `mauve #cba6f7`, `teal #94e2d5`, `blue #89b4fa`, `green #a6e3a1`, `yellow #f9e2af`, `peach #fab387`, `red #f38ba8`. Light: the catppuccin-latte values of the same tokens.
  - A table `M.NEW_STYLES` with one entry per group in the contract's table: `{name, herdr = function(t) return attrs end, link = '<colorscheme link>'}`.
  - `define()` picks the preset from `(vim.g.specforge or {}).ui and .preset or 'herdr'`. It uses `link` when the preset is `colorscheme`, when `termguicolors` is off, or when the preset is unknown (one `vim.notify` WARN per session for an unknown one).
  - The new groups are re-defined only when empty or still exactly what SpecForge last set: the existing `last` / `same()` rule, extended from `COMPUTED` to every new group.
  - Under `herdr`: `SpecForgeQuestion` = `{bg = surface0, bold = true}`, and `SpecForgeAgentText` = `{fg = subtext0, italic = true}`. Under `colorscheme`: their 008 defaults.
  - Give `SpecForgeStale` and `SpecForgeUnregistered` their new defaults.
  - Update the header comment's table.
- [ ] T004 In `lua/specforge/ui.lua`, add `M.separator(title, width)` → `line, marks` (contracts/ui.md, "ui.separator"):
  - The line is `'──── ' .. title .. ' '` followed by `─` up to `width - 1` display cells (`vim.fn.strdisplaywidth`).
  - Marks: the title in `SpecForgeSection`, the rule characters in `SpecForgeRule`, as 0-based byte columns (`─` is 3 bytes).
  - `width < strdisplaywidth(title) + 6`: cut the title at the last space that fits and append `…`. `width < 12`: the rule alone.
  - Also add `M.section(lines, marks, title, width, opts)`. It appends an empty line (unless `opts.top`, or `#lines == 0`, or the last line is already empty), then the separator, then one empty line. It shifts the marks to the new line numbers.
- [ ] T005 In `lua/specforge/ui.lua`, add `M.wrap(text, width, first, hang)` → `lines` (contracts/ui.md, "ui.wrap"):
  - Split at runs of spaces so that `strdisplaywidth(prefix .. line) <= width`.
  - A word longer than the room is split at the room (by characters, `vim.fn.strcharpart`).
  - `hang` defaults to `first .. '  '`. An empty `text` gives `{first}`.
  - Invariant: `table.concat(words of output, ' ') == table.concat(words of text, ' ')`.
- [ ] T006 In `lua/specforge/ui.lua`, add `M.ACTIONS` (the action_id → word table of contracts/ui.md, "ui.keys", every row) and `M.keys(list, width)` → `lines, marks`:
  - Each `{key, action_id}` renders as `'[' .. key .. '] ' .. M.ACTIONS[action_id]`. An unknown `action_id` is an error (`assert`), so a typo fails tests.
  - Hints are joined with two spaces and wrapped between hints only, when the next hint would pass `width`.
  - Marks: `[key]` in `SpecForgeKey`, the word in `SpecForgeKeyAction`.
- [ ] T007 In `lua/specforge/ui.lua`, extend `M.apply(buf, marks)` with two optional mark fields, keeping the existing ones working:
  - `bar = '▌' | '│'` with `bar_group`: an extmark at col 0 with `virt_text = {{bar, bar_group}}` and `virt_text_pos = 'inline'`. The bar is never part of the buffer text.
  - `band = true`: `line_hl_group = M.QUESTION` (as `whole_line`) plus `hl_eol = true`.
  - Add `M.on_resize(buf, render)`: a buffer-local `WinResized` / `VimResized` autocmd, in group `SpecForgeResize<buf>`, that calls `render()` after 50 ms of quiet (one `vim.uv` timer per buffer), only when the width of the buffer's window changed since the last render. The group is cleared on `BufWipeout`.
- [ ] T008 Write the foundational cases in `tests/readable.lua`:
  - **U4**: `ui.separator('Agent output (not stored)', w)` for w = 40, 14 and 10 gives the whole title, a title cut at a word with `…`, and the rule only. Display width is `w - 1` in all three.
  - `ui.wrap` on a 300-character text at 40, with prefixes `'│ '` and `'│   '`: the joined words are equal, and every line fits.
  - `ui.keys` of 9 hints at 40: no hint is split across lines.
  - **U11**: define `SpecForgeTab` and `SpecForgeKey` by hand, then `:colorscheme default`: the hand definitions are kept. Then `vim.g.specforge.ui = {preset = 'colorscheme'}` and `ui.setup()`: every new group is a link. Then `notermguicolors` with the `herdr` preset: links. Every new group has fg, bg or a link.
  - **U12**: render the inbox with agent text containing `──── X ────`, `[t] reply` and `▌`. No `SpecForgeSection`, `SpecForgeKey` or band mark lands on those lines (this needs US1, US2 and US6; leave a `pending` note, and enable it in T066).

**Checkpoint**: `sh tests/offline.sh` is still green. Nothing renders with the helpers yet.

---

## Phase 3: User Story 1 — Every view is visibly split into parts (P1) 🎯 MVP

**Goal**: titled separators with breathing space in the dashboard, inbox, audit, rules and usage views (P1, P7).

**Independent test**: U1–U3 and U8.

- [ ] T009 [US1] In `lua/specforge/dashboard.lua` `build()` (line ~682), replace the plain section starts with `ui.section`:
  - `Inbox (<n>)`: replaces the `add(string.format('Inbox (%d)', …))` line and its trailing `add('')`.
  - `Projects`: before the `tree()` loop. Also before the `No projects registered…` line when there are no projects.
  - `Messages`: where the messages part starts. Find it with `grep -n "Messages" lua/specforge/dashboard.lua`.
  - The header block (title, hints, Herdr line, usage line, app lines) stays first, with no separator above it.
  - Pass the window width that `build()` already computes. `add()` must carry the separator marks: extend `add(text, item, lmarks)` callers with `ui.separator`'s marks, shifted to columns.
  - Rows without an item (separators, empty lines) must stay skipped by `move(1/-1)`. Check `move` and fix it if it relies on `S.items[row]` being set only for real rows.
- [ ] T010 [US1] In `lua/specforge/dashboard.lua`, call `ui.on_resize(S.buf, render)` once when the dashboard buffer is created (`M.open`, line ~2962), and set window-local `wrap = false` on the dashboard window wherever it is opened (research R6).
- [ ] T011 [US1] In `lua/specforge/inbox.lua` `M._render_view()` (line ~1680), replace the `add(string.rep('─', …))` divider:
  - `ui.section('Question')` for a waiting item, or `ui.section('Blocked')` for a 006 prompt, before the details.
  - `ui.section('Judge')` before the judge lines (only when `policy.lines(it)` is not empty).
  - `ui.section('Agent output (not stored)')`, replacing the `Recent output (not stored)` line.
  - The item's key line moves after the judge lines (design.md, "Inbox"). It stays the old `Keys: …` text until T046.
  - Separator lines are marked `whole` so the final width pass never adds `…` to them.
  - Call `ui.on_resize(V.buf, M._render_view)` where the view buffer is created (line ~2090 / ~2132), and set `wrap = false` on its window.
- [ ] T012 [P] [US1] In `lua/specforge/audit.lua` `render()` (line ~553), group the entries by project, keeping the existing order inside each group. Write `ui.section(project_label(p))` before each group, with `Outside registered projects` for entries without a project. Keep `V.rows[line] = e` for entry lines only. Apply the separator marks with `ui.apply(V.buf, marks)` after `nvim_buf_set_lines`. Add `ui.on_resize` and `wrap = false` in `M.open_view` (line ~655).
- [ ] T013 [P] [US1] In `lua/specforge/rules.lua` `render()` (line ~832), make `section(title, list_key)` write `ui.section(title)` instead of a plain title line. Keep today's grouping for now; US8 regroups it. Apply the marks, and add `ui.on_resize` and `wrap = false` in `M.open_view` (line ~996).
- [ ] T014 [P] [US1] In `lua/specforge/usage.lua` `M.lines()` / `M.render()` (line ~481), put the view's existing groups under `ui.section('Today')`, `ui.section('By project')` and `ui.section('By kind')`. Map them to the existing group headings: read `M.lines` first and keep the content unchanged. `M.lines` returns marks too, as a second value. `M.render` applies them, and opening adds `ui.on_resize` and `wrap = false`.
- [ ] T015 [US1] In `tests/readable.lua`, add the cases below (quickstart.md).
  - **U1**: dashboard with 2 inbox items, both projects and 1 message, at each width. The separator lines `Inbox (2)`, `Projects` and `Messages` appear in that order, each with one empty line before and after. Title and rule marks are present, and no line is wider than the width.
  - **U2**: inbox on a waiting item with a decision, and on a blocked 006 prompt. The parts and their order are as quickstart.md says.
  - **U3**: audit, rules and usage. Their separators are present, and the first line of each view is not empty.
  - **U8**: inbox at 120, then `nvim_win_set_width` to 50. Within 100 ms (`T.wait_until`), every line is ≤ 50 and the separators are re-drawn.
- [ ] T016 [US1] Run `tests/offline.sh`. Update the assertions in the existing suites that read the old dividers or titles (for example `Recent output (not stored)` in `tests/inbox.lua` and `tests/waiting.lua`, and the rules-view and audit-view first lines in `tests/judge_rules.lua` and `tests/inbox.lua`) to the new separator lines. Change no behaviour assertion.

**Checkpoint**: U1–U3 and U8 pass, and every suite is green.

---

## Phase 4: User Story 2 — The decision to make stands out in the inbox (P1)

**Goal**: the band covers the agent's whole question message, options and recommendation included, with no detection (P9, clarification 1, research R5).

**Independent test**: U5.

- [ ] T017 [US2] In `lua/specforge/adapters/claude.lua` `M.read_waiting(screen)` (line ~233), also return `turn = msg` (the message lines already computed, after removing trailing empty lines) in the waiting result. Also return it in the not-waiting result whenever the message was found, as `{waiting = false, question = '', turn = msg}`, so that a turn found only by the judge can be banded. Do not change `question`, the waiting decision or `M.MAX_QUESTION`.
- [ ] T018 [US2] In `lua/specforge/inbox.lua`, carry `turn` along without storing it:
  - `set_wparse` (line ~483) keeps `wp.turn`.
  - Where a judge-sourced `wparse` is built (lines ~519, ~535, ~537), copy `turn` from the adapter's parse of the same screen.
  - `M.waiting_fingerprint` (line ~285) must keep using `question` only. Add a code comment.
  - `M.waiting_base` (line ~1380) must not write `turn`.
  - `policy.build_input` must not receive it. Check `policy.lua:310–320`, which copies only `waiting` and `question`.
  - Add `question_lines = positive(g.question_lines, 40)` to the inbox config (line ~85).
- [ ] T019 [US2] In `lua/specforge/inbox.lua` `M._render_view()`, for a waiting item, build the band lines:
  - Take `it.wparse.turn` when it is a non-empty list, otherwise the `question` lines. When the turn has more than `question_lines` lines, keep the last `question_lines` lines and add the SpecForge line `… <k> earlier lines of this message are under Agent output` (plain style, not banded) before them.
  - Each band line goes through `ui.wrap(line, width, '  ', '    ')`. Every resulting line is marked `{band = true, bar = '▌', bar_group = 'SpecForgeQuestionBar'}` and `whole`.
  - Replace `add_question`'s whole-line `ui.QUESTION` tag with these marks.
  - Under `Agent output (not stored)`, show only the context lines above the message. When `turn` is known, drop the context lines that are equal to the turn's lines (compare `audit.clean`ed text, from the bottom), so the message is not shown twice.
  - For a blocked 006 prompt, keep 006's question and choices rendering, but give its question lines the same band and bar marks.
- [ ] T020 [US2] In `lua/specforge/dashboard.lua`, the inbox excerpt line (`inbox.line_for`, used at line ~773): keep its single line, and replace its `ui.QUESTION` range mark with a band mark plus `▌` on that line (FR-003). Do not cut the excerpt more than today.
- [ ] T021 [US2] In `tests/readable.lua`, add **U5**:
  - The `CLARIFY` screen on a waiting item, at each width. Every line from `Question 1:` through `You can reply …` (wrapped lines included) has a `line_hl_group == 'SpecForgeQuestion'` mark and an inline `▌`. None of those lines has `SpecForgeAgentText`. The two `⏺ Read …` lines are under `Agent output` with `SpecForgeAgentText`.
  - A 50-line message: 40 lines are banded, and the line `… 10 earlier lines of this message are under Agent output` is present.
  - The audit record of the item has no `turn` field, and the fingerprint is equal to that of the same screen with the table removed (`question` unchanged).
- [ ] T022 [US2] Run `tests/inbox.lua`, `tests/waiting.lua` and `tests/judge_rules.lua`. Update their assertions on question lines or recent output that the band changes. Keep every behaviour assertion.

**Checkpoint**: U5 passes, and the inbox and waiting suites are green.

---

## Phase 5: User Story 3 — The `?` page starts with a quick start (P1)

**Goal**: a help float with Quick start, Keys, Colours and Words, and a README with the same quick start (P4).

**Independent test**: U13 and U14. SC-008 is checked by Review 1's verifier (dogfooding D6).

- [ ] T023 [US3] In `lua/specforge/ui.lua`, add `M.QUICK_START`, a list of the four steps worded exactly as in design.md, "Help page". Steps are numbered `1`–`4`, and each step is one string that `ui.wrap` breaks with a 3-column hanging indent. Add `M.WORDS`, a list of `{term, meaning}` with every entry in contracts/ui.md, "Help page" → **Words**:
  - `complete` = "worktree, workspace and feature tag are all there"
  - `missing: …` = "what w would still create"
  - `[by tag]`, `[by branch]` and `[by current feature]`, as in today's `M.LEGEND`
  - `observed 17 h ago` = "old data: the last read failed or a re-read is pending"
  - a dimmed worktree = "a worktree not registered yet: a registers it, D all of them"
  - `judge: off (project unknown)` = "the agent is outside every registered project, so no judge runs for it"
  - `judge: here` / `judge: in the … tab` = "which SpecForge tab runs the judge for a project"
  - `S1 built-in` = "the starter rule; S in the rules view brings it back"
  - `Herdr: <name>` and `SpecForge model calls today`, as in `M.LEGEND`
- [ ] T024 [US3] In `lua/specforge/ui.lua`, replace `M.legend()` with `M.help(width)` → `lines, marks, section_rows`:
  - First the line `ui.keys({{'q','close'},{']]','next_part'},{'[[','prev_part'}})`, then an empty line.
  - Then `ui.section('Quick start')` with the wrapped steps.
  - `ui.section('Keys')`: for each view in the order Dashboard, Inbox, Rules, Audit, Usage, Vocabulary, Reader, Help, a line with the view name, then that view's `ui.keys` list wrapped with a 2-column indent. The lists are read from the constant tables `M.VIEW_KEYS[view]`, which T046–T049 make the single source of each view's hints. Until then, define them here from today's keys (spec, Context).
  - `ui.section('Colours')`: `M.LEGEND` plus one sample row per new group. Samples and meanings come from contracts/ui.md, styled as in today's `legend()`.
  - `ui.section('Words')`: the `M.WORDS` rows.
  - `section_rows` lists the separator line numbers. Keep `M.LEGEND` as data.
- [ ] T025 [US3] In `lua/specforge/dashboard.lua`, replace `M.open_legend()` (line ~2829) with `M.open_help()`:
  - A centred float, `width = math.min(84, vim.o.columns - 4)`, `height = math.floor(vim.o.lines * 0.9)`, `border = 'rounded'`, `title = ' SpecForge help '`, `title_pos = 'center'`, `winhighlight = 'FloatBorder:SpecForgeHelpBorder,FloatTitle:SpecForgeHelpBorder'`, `wrap = false`.
  - The buffer is `nomodifiable`, with `buftype = 'nofile'` and `bufhidden = 'wipe'`. The cursor goes to `{1, 0}`.
  - Buffer keys: `q`, `?` and `<Esc>` close it. `]]` and `[[` move to the next and previous row in `section_rows` (no wrap-around).
  - Map `?` in the dashboard to `M.open_help`, with desc 'Show help: quick start, keys, colours'.
  - Add `ui.on_resize` for the float: redraw `M.help(width)` at the new width and resize the float.
- [ ] T026 [P] [US3] In `README.md`:
  - Add a `## Quick start` section before `## Usage`, with the four steps exactly as in `ui.QUICK_START`, as a numbered Markdown list. Key names stay in backticks, so the help page's `[a]` is `` `a` `` here.
  - In `## Usage`, change the `?` row of the key table to `help: quick start, keys, colours, words`.
  - Make the key table list every key in `ui.VIEW_KEYS.Dashboard`.
  - Add short key lists for the inbox, rules (`R`) and audit (`L`) views, taken from `ui.VIEW_KEYS`.
- [ ] T027 [US3] In `tests/readable.lua`, add the cases below.
  - **U13**: `press('?')` on the dashboard.
    - A float is open, with the title ` SpecForge help ` and the cursor on line 1.
    - Line 1 is the key line, and the first separator is `Quick start`, followed by the four steps.
    - The separators `Keys`, `Colours` and `Words` follow in order.
    - `]]` from line 1 lands on `Quick start`, then `Keys`. `[[` goes back.
    - `q` closes it. Repeat the close with `?` and `<Esc>`.
  - **U14**: read `README.md`.
    - The numbered list under `## Quick start` equals `ui.QUICK_START`, with `[x]` mapped to `` `x` `` and the whitespace normalised.
    - Every key in `ui.VIEW_KEYS.Dashboard`, `.Inbox`, `.Rules` and `.Audit` appears in the README in backticks.

**Checkpoint**: U13 and U14 pass. `?` opens the help page.

---

## Phase 6: User Story 4 — The judge's tab is known, and its decisions reach every tab (P1)

**Goal**: the header says where each project's judge runs, and judge-found questions show in every tab (P12, D1, clarification 2, research R9 and R10).

**Independent test**: U17–U20.

- [ ] T028 [US4] In `lua/specforge/judgelock.lua`, add the holder file (contracts/judge-sharing.md, "Holder file"):
  - `M.holder_path(project)` = `M.dir() .. '/' .. sha256(project or '') .. '.holder'`.
  - In `M.acquire`, whenever it returns true, write `{pid = os_getpid(), pane_id = vim.env.HERDR_PANE_ID or vim.NIL, project = project, time = os.time()}` as JSON. Write it to `holder_path .. '.' .. pid .. '.tmp'` with mode 0600, then `uv.fs_rename` it into place.
  - Write only when the file is missing, or its `pid` or `pane_id` differs, so it is not written on every judge call.
  - `M.release` removes the holder file of every lock it removes.
  - Do not change the `.lock` format or `read_pid`.
- [ ] T029 [US4] In `lua/specforge/judgelock.lua`, add `M.holder(project)` → `{mine, pid, pane_id}` or nil. It never takes the lock.
  - Read the lock's PID. When there is none, or that process is not `alive`, return nil.
  - `mine = pid == os_getpid()`.
  - Read and decode the holder file. Use its `pane_id` only when its `pid` equals the lock's PID; otherwise `pane_id = nil`.
- [ ] T030 [US4] In `lua/specforge/dashboard.lua`, add `judge_header()` → `text, marks` (contracts/ui.md, "Header: where the judge runs").
  - For each registered project in `S.order` (main checkouts only, once each) whose `policy.mode_for(path, main) ~= 'off'`, compute `where` from `judgelock.holder(main)`:
    - `here` when `mine`.
    - `{tab = <label>}` when `pane_id` is found in `S.herdr.snapshot.panes`. The label is that pane's workspace label from `snapshot.workspaces`, cleaned with `agents.sanitize`.
    - `{pid = n}` when it holds another PID and the pane is unknown.
    - `not_started` when there is no holder.
  - Group the projects by `where` in registry order. The text is `judge: here (show for a, auto for b) · in the <label> tab (show for c) · not started for d (starts at the next finished turn)`, with `in another SpecForge (PID n)` for a PID holder.
  - Mark the whole judge text in `SpecForgeJudge`.
  - Insert the lines after the Herdr line in `build()`, wrapped with `ui.wrap(text, width, '', '  ')`. Add none when the list is empty.
- [ ] T031 [US4] In `lua/specforge/dashboard.lua`, while the dashboard is open, watch `judgelock.dir()` with a `vim.uv` `fs_event`.
  - Create the folder with `vim.fn.mkdir(dir, 'p', 448)` if it is missing.
  - Debounce events to 200 ms, then `render()`.
  - Start the watch in `M.open` and stop it in `M.close`, closing the handle.
  - Also re-render the header on `r` and when the tab is shown again (016's existing refresh path).
  - A crashed or killed holder removes nothing, so no event comes (analysis U1): while the dashboard is open and the header names a holder in another process, run a 3 s `vim.uv` timer that calls `judgelock.holder` for those projects (a signal-0 check, no file write) and calls `render()` only when a holder's liveness changed. Stop the timer when no holder elsewhere is named, and in `M.close`.
- [ ] T032 [US4] In `lua/specforge/inbox.lua`, add the follows (contracts/judge-sharing.md, "Following the holder"; data-model.md, "Follow"):
  - Add `I.follows = {}`, keyed by pane_id, each `{pane_id, completion, project, since, rec}`.
  - Change `judge_on(rec)` (line ~454) to return `nil, 'elsewhere'` when the mode is on and `judgelock.acquire` is false. Where `judge_on` returns `'elsewhere'` and the adapter's parse is not `waiting`, call `follow(rec, lines)` instead of hiding the turn for good.
  - `follow(rec, lines)` stores the follow and calls `check_follow(f)`.
  - `check_follow(f)` takes `h = audit.history(f.project, {terminal_id = rec.terminal_id, session = rec.session})`, then:
    - If `h.decided[f.completion] == true` or `h.dev_replied[f.completion]`, end the follow.
    - If `r = h.decided[f.completion]` is a table with `r.judge.outcome` `proposed` or `asked`, read the pane (`herdr.read_pane`, as `read_context` does). If `M.on_screen(r.question, screen)`, `set_wparse(rec, {waiting = true, question = r.question, source = 'judge', turn = <adapter turn of that screen>})`, `rec.shared = true`, `list_rec(rec)` and `policy.restore(rec, r)`. Store `f.rec_id = r.id`, so a newer record (re-judge) restores again.
  - End the follow, and `hide_rec` its item, wherever a waiting item is dropped today (works, blocks, ends, new completion).
  - When `judge_on` later returns the policy for that project (this Neovim took the lock; spec User Story 4, scenario 7): end every follow of that project, but do **not** hide a shown item. Set `rec.shared = false`, keep `rec.decision` as restored, and make sure the item's current completion is not judged again (it already has a decision record: `history_of(it).decided[completion]` gives `status = 'restored'` in `policy.judge_turn`). Pending follows of that project simply end; the next turns are judged here.
  - Late placement (spec edge case; analysis U2): register a callback on the registry change that 016's inbox/watch path already handles. After agents are placed again, for every agent newly placed in a project with the judge on and held elsewhere, whose state is `idle` or `done`, whose turn the adapter did not read as waiting, and which has no follow and no listed item, call `follow(rec, lines)` with a fresh screen read.
  - A follower never calls `policy.judge_turn` or `decide_item`.
- [ ] T033 [US4] In `lua/specforge/inbox.lua`, while `next(I.follows)` exists, watch `audit.dir()`.
  - Use `fs_event` with a 200 ms debounce. On an event for file `<key>.jsonl`, run `check_follow` for the follows whose `registry.key(project)` equals `<key>`. Close the watch when no follow is left.
  - As a fallback, on the existing inbox tick, run `check_follow` for every pending follow at most once every 3 s (track `f.checked_at`).
- [ ] T034 [US4] In `lua/specforge/inbox.lua` `M._render_view()`, for a `shared` item, the first details line reads `Waiting for a reply · read by: <judge> judge (in the <label> tab)`, where the label comes from `judgelock.holder(it.main or it.project)` and the snapshot, as in T030. Every key stays available (clarification 2): check `answer_text`, `accept_selected`, `learn_selected`, `skip_selected` and `focus_selected` for any `judge_on`- or lock-based early return that refuses shared items, and remove only such a refusal. `y` sends `policy.proposal(it)`, as for any restored proposal. `s` stays local (`it.skipped`).
- [ ] T035 [US4] In `tests/readable.lua`, add the cases below. The second Neovim is a child `nvim --headless --clean -l <script>` with the same `XDG_STATE_HOME`, started with `vim.system`, as `tests/sync.lua` line ~96 does. It talks to the same fake Herdr socket and writes its observations to a JSON file the test polls.
  - **U17** (10 runs): the first Neovim acquires `proj`'s lock with `HERDR_PANE_ID` set to a pane of the fake workspace labelled `proj`.
    - The first's header has `judge: here (show for proj)` and `not started for proj2`. The child's header has `judge: in the proj tab (show for proj)`.
    - Graceful: after the first Neovim's `judgelock.release()`, the child's header no longer names it within 5 s.
    - Crash (analysis U1): start the holder as a second child process instead, and kill it with `SIGKILL` (`vim.uv.kill(pid, 'sigkill')`), so its lock and holder files stay behind. Within 5 s the other Neovim's header no longer names it (`not started for proj …`).
  - **U18** (10 runs): an agent in `proj` ends a turn whose screen the adapter does not read as waiting. The fake judge (in the holder) returns a found question with a proposal.
    - Within 5 s, the child lists the item, with the same mark and proposal, and counts it waiting. Its details say `(in the proj tab)`.
    - `FJ.calls` in the child is empty, and the audit file has exactly one `decision` record for that completion.
    - Late placement (analysis U2): repeat with `proj` registered in the holder only. Register it in the child after the decision is written: within 5 s of the registration, the child lists the item.
  - **U19**: as U18. `y` in the child gives one `authorized` record with `authorized_by = 'developer'` before one `sent`, and the fake agent receives the line once. Then the agent works, and within 5 s neither Neovim lists the item. Repeat with `t` in the holder: the same result.
  - **U20**: as U18. A rules change in the holder re-judges to `asked`, and the child's item shows `asks you` within 5 s. Then the holder exits, and a second agent of `proj` ends a turn, so the child takes the lock. The first agent's item is still listed in the child, with its decision (scenario 7), and that turn gets no judge call. The second agent's turn is judged in the child (one `FJ` call). The child has no follows left. When the first agent works, its item leaves.
- [ ] T036 [US4] Run `tests/sync.lua` and `tests/judge_rules.lua`, which exercise the 014 lock and re-judging, and keep them green. Any assertion that expected a non-holder to list nothing for a judge-found turn is updated to the D1 behaviour, with a comment `-- 019 D1`.

**Checkpoint**: U17–U20 pass. Two tabs agree on where the judge runs and on what waits.

---

## Phase 7: User Story 5 — Each kind of row has its own look, in Herdr's terms (P2)

**Goal**: row styles, `workspace "<label>"`, `tab N "<label>"`, no raw IDs, and the 016–018 lines styled (P3, P6, research R3 and R4).

**Independent test**: U9 and U10.

- [ ] T037 [US5] In `lua/specforge/agents.lua` `M.build` (line ~308), after the `ws_label` pass, map `tab_id` to its tab from `snapshot.tabs`. For each view `v` with `v.tab_id` (make sure `M.views` copies `pane.tab_id` into the view), set:
  - `v.tab_number = tab.number`
  - `v.tab_label = M.sanitize(tab.label)` when it is not empty and not equal to `tostring(tab.number)`, else nil, cut to 40 characters with `M.sanitize(label, 40)`
  - `v.tab_panes = tab.pane_count`
  Views from the Herdr app (012) may lack tabs: leave the fields nil.
- [ ] T038 [US5] In `lua/specforge/dashboard.lua`, rewrite `agent_text(v, tail)` (line ~376) to the row grammar (contracts/ui.md, "Row grammar", Agent):
  - The text is `<name> · tab <n>[ "<label>"][ · <k> panes] · <state>`, with `tab ?` when `tab_number` is nil, followed by the existing status text, UNCERTAIN, `· Herdr: <label>` and `· app` suffixes, then `tail`.
  - Drop `(pane <id>)`.
  - Marks: the name in `SpecForgePane`, `tab …` in `SpecForgeTab`, the state word as today, the Herdr suffix in `SpecForgeDim`, and `UNCERTAIN` in `SpecForgeWarn`.
- [ ] T039 [US5] In `lua/specforge/dashboard.lua` `workspace_text(path, fid)` (line ~431), the Workspace row reads `workspace "<label>"` when the Herdr workspace has a label, otherwise `workspace`, followed by the existing parts joined with ` · `. Drop `st.workspace.workspace_id`. Keep `complete`, `missing: …` and the `none` text, which becomes `workspace — none ([w] open one)`, with `[w]` from `ui.keys`. Return marks too (`workspace "<label>"` in `SpecForgeWorkspace`) and pass them through `add` at its call site (line ~889).
- [ ] T040 [US5] In `lua/specforge/dashboard.lua` `build()`, add the row marks:
  - The project name: `SpecForgeProject`, on both the flat-project and main-checkout heads.
  - The feature id: `SpecForgeFeature` when no live agent, keeping `SpecForgeFeatureActive` when there is one.
  - Artifact rows: `SpecForgePhaseFile` instead of `ui.DIM` (lines ~880–887). The constitution row stays `SpecForgeDim`.
  - Unregistered worktree rows (017): the whole row in `SpecForgeUnregistered`. Its registration hint becomes `ui.keys({{'a','add'},{'D','register_all'}})` text and marks.
- [ ] T041 [US5] Style the 016–018 lines (FR-014):
  - `observed <age>` / `last read …`: already `SpecForgeStale`.
  - The "Herdr events were missed" warning, `OUTDATED —` and `UNCERTAIN —` in `lua/specforge/dashboard.lua`: `SpecForgeWarn` on the word and its dash.
  - In `lua/specforge/policy.lua` `M.lines` (line ~512): mark `judge: off (project unknown)` with `SpecForgeJudge` by returning marks. Change `M.lines(it)` to return `lines, marks` with 0-based columns per line; the existing callers ignore the second value.
  - The task-state facts and the overlap and send-now dialog words stay text (dialogs: research R7).
- [ ] T042 [US5] In `tests/readable.lua`, add the cases below.
  - **U9**: expand `proj` and the feature that has the workspace, with the fake snapshot of T001.
    - Rows contain `workspace "proj"`, `claude · tab 2 "stats impl" · working  [by tag]`, and a tab-1 agent with `tab 1 · 2 panes`.
    - No line contains a `w1`-style workspace id or `:p`. Use `string.find` with the fake ids from the snapshot.
    - Each row kind has its group mark: `SpecForgeProject`, `SpecForgeFeature`/`Active`, `SpecForgePhaseFile`, `SpecForgeWorkspace`, `SpecForgeTab` and `SpecForgePane`.
  - **U10**: one setup with each 016–018 line:
    - a stale feature (a failing re-read)
    - the unregistered worktree
    - an unknown-project waiting item with the judge on for `proj`
    - the task facts of `001-done`
    - `S1 (built-in)` in the rules view
    Assert each line's group as in quickstart.md.
- [ ] T043 [US5] Run every suite. Update the assertions that read `Agent <name> (pane …)`, `Workspace w…` or `Workspace — none (press w …)` (expect them in `tests/agents.lua`, `tests/workspaces.lua`, `tests/start_any.lua`, `tests/sync.lua` and `tests/support.lua`'s `feature_text` helpers) to the new grammar. Placement and state assertions stay as they are.

**Checkpoint**: U9 and U10 pass. Rows read in Herdr's terms.

---

## Phase 8: User Story 6 — One key-hint style everywhere (P2)

**Goal**: `[key] action` from `ui.keys`, with one vocabulary, in every view (P8).

**Independent test**: U6.

- [ ] T044 [US6] In `lua/specforge/ui.lua`, define `M.VIEW_KEYS` as the single source of each view's hint list (action ids from `M.ACTIONS`). If T024 already defined it, make it final here:
  - `Dashboard`: two groups. The first is `j/k move, Enter open, n new_feature, w workspace, A agent, X close_ws, f pane`. The second is `i inbox, L audit, R rules, U usage, a add, D register_all, d discover, r refresh, x remove, v vocabulary, ? help, q close`.
  - `Inbox`: `j/k select, 1-9 answer, t reply, y accept, m rule, s skip, f pane, L audit, q close`.
  - `Rules`: `j/k move, e edit_kind, r edit_reply, c plan, t toggle, D delete, S restore, q close`.
  - `Audit`: `p next_project, a all, A auto_only, m rule, q close`.
  - `Usage`: `r refresh, C clear, q close`.
  - `Vocabulary`: `j/k move, Enter open, q close`.
  - `Reader`: `K explain, gK explain_again, gs brief, gS brief_again`.
  - `Help`: `q close, ]] next_part, [[ prev_part`.
- [ ] T045 [US6] In `lua/specforge/dashboard.lua`, replace `HINTS` (line ~43) and its `add` loop (line ~710) with `ui.keys` of the two `VIEW_KEYS.Dashboard` groups at the window width, carrying their marks. This changes `[?] colours` to `[?] help` and `[f] focus agent` to `[f] pane` (the inbox's word for the same action), and adds `[D] register all`.
- [ ] T046 [US6] In `lua/specforge/inbox.lua` `M._render_view()`:
  - The header hint line (line ~1731) becomes `ui.keys(VIEW_KEYS.Inbox, width)`.
  - The per-item `Keys: …` lines (lines ~1782, ~1811, ~1818) become `ui.keys` of the keys that apply, in this order: `t reply` (`t text` → `reply` too), `y accept` when there is a proposal, `m rule` when allowed, `s skip`, `f pane`. A blocked item's line is `1-N answer` (`{'1-'..n, 'answer'}`, or `{'1','answer'}`), then `t reply` when there is free text, then `s skip`, `f pane`.
  - No `Keys:` prefix remains.
- [ ] T047 [P] [US6] In `lua/specforge/rules.lua` (line ~838), `lua/specforge/audit.lua` (line ~562), `lua/specforge/usage.lua` (`M.KEYS_LINE`) and `lua/specforge/vocabulary.lua` (line ~64), replace each hard-coded hint line with `ui.keys(ui.VIEW_KEYS.<View>, width)` and apply its marks with `ui.apply`. Vocabulary's `[Enter] open source` becomes `[Enter] open`.
- [ ] T048 [P] [US6] In `lua/specforge/reader.lua`, change `M.KEY_HINT` (line ~14) and `brief_keys` (line ~25) to `[key] action` text built from `ui.keys` (`[K] explain  [gK] explain again  [gs] file brief  [gS] new brief`; brief view: `[Enter] open  [K] explain  [gS] new brief  [q] close`). Keep the reader's own placement of the line, and mark it if its buffer allows marks; otherwise text only. Change the `outdated_*` texts' `· gK to explain again` to `· [gK] explain again`.
- [ ] T049 [US6] In `tests/readable.lua`, add **U6**:
  - Render the dashboard, inbox (waiting, blocked and shared items), rules, audit, usage, vocabulary and help, plus the reader's hint text.
  - Every line containing `[` + key + `]` matches `^%[[^%]]+%] [%w ]+` per hint. No line contains `Keys:`.
  - Every action word appears in `ui.ACTIONS` values, and each key's `[x]` has a `SpecForgeKey` mark.
  - No action id maps to two words, and no key maps to two words across views (`f` is `pane` in the dashboard and the inbox; analysis C1).
- [ ] T050 [US6] Run every suite. Update the assertions on the old hint texts (`[?] colours`, `Keys: t reply · …`, `[Enter] open source`, the reader's `K explain · gK …`) in `tests/inbox.lua`, `tests/waiting.lua`, `tests/reader.lua`, `tests/usage.lua` and `tests/judge_rules.lua`.

**Checkpoint**: U6 passes. There is one hint style everywhere.

---

## Phase 9: User Story 7 — The judge's words are whole, and the audit speaks the inbox's colours (P2)

**Goal**: a wrapped judge block with a teal rule, and audit rows styled with rule ids (P10, P19, research R11).

**Independent test**: U7 and U15.

- [ ] T051 [US7] In `lua/specforge/policy.lua`, add `M.block(it)` → a list of `{label, text, group}`, built from the same data as `M.lines(it)`. Keep `M.lines` as the text form, for its existing callers and tests.
  - The verdict, with no label: `show · would reply with S1 "<reply>"`, `auto · replied with S1 "<reply>"` or `show · asks you — <reason text>`. Use `mode_text` and the same texts `M.lines` uses today.
  - `rule S1:` with its kind.
  - `reason (derived):` with the reason, keeping `from <judge>` in the label as today: `reason (from ai, derived):`.
  - `suggested kind (derived):`.
  - `facts:` with `facts_line` minus its `facts: ` prefix.
  - Do not cut with `M.MAX_REASON` / `M.MAX_KIND` beyond what is stored: the stored values are already bounded.
- [ ] T052 [US7] In `lua/specforge/inbox.lua` `M._render_view()`, render the `Judge` part from `policy.block(it)`.
  - Each entry is `ui.wrap((label and (label .. ' ') or '') .. text, width, '  ', '    ')`.
  - Every line gets `bar = '│', bar_group = 'SpecForgeJudge'` and is marked `whole`.
  - Marks: `SpecForgeJudgeLabel` on the label, and `SpecForgeJudge` on `show`/`auto` and the rule id.
  - The pending state (`Judge: judging…`) becomes one line `judging…` under the separator. An unknown-project item gets one line, `judge: off (project unknown)`.
  - In the final width pass, lines marked `whole` are not cut.
- [ ] T053 [US7] In `lua/specforge/audit.lua`, make `M.row_text(e)` return `row, marks` (the existing callers use the first value).
  - The quoted question gets `SpecForgeQuestion`, as an `hl_group` range, not a band.
  - The reply in quotes, or after `→`, gets `SpecForgeReply`.
  - `judge (<mode>)`, `policy (<mode>)` and `auto` get `SpecForgeJudge`.
  - `e.outcome_text` gets `SpecForgeOk` for `confirmed` and `SpecForgeWarn` for `not confirmed`, `refused` and `send failed`.
  - On waiting-item rows sent or decided by the judge, append ` · <rule id>`. The id comes from `h.judge.rule.id`, or from `h.authorized.rule.id`, or from the authorized record's `judge.rule.id`: check which fields 007 and 018 write with `grep -n "rule = " lua/specforge/inbox.lua lua/specforge/policy.lua`.
  - `render()` applies the marks, shifted to their line numbers.
- [ ] T054 [US7] In `tests/readable.lua`, add the cases below.
  - **U7**: a decision with a 300-character reason, kind and facts, at 60 and 40.
    - For each, the joined words of the wrapped lines equal the input.
    - Continuation lines start with `'    '`, and no judge line ends in `…`.
    - Each judge line has an inline `│` in `SpecForgeJudge`, and `reason (derived):` has `SpecForgeJudgeLabel`.
  - **U15**: write audit records in the formats 006/007/018 produce:
    - a developer reply, confirmed
    - a show-mode decision
    - an auto reply with S1, confirmed
    - an auto reply with P1, not confirmed
    Open the audit: the groups are as listed in quickstart.md, the judge rows end with `S1` and `P1`, and the outcome groups are right.
- [ ] T055 [US7] Run every suite. Update the assertions that read `policy.lines` output only where its text changed, which should be none. Update the audit row assertions only for the added ` · S1`.

**Checkpoint**: U7 and U15 pass.

---

## Phase 10: User Story 8 — Built-in rules look like a system default (P3)

**Goal**: a `Built-in` part first in the rules view, and the same tag wherever S1 is named (P17, research R11).

**Independent test**: U16.

- [ ] T056 [US8] In `lua/specforge/rules.lua` `render()`:
  - Show the built-in rules (`M.is_builtin(r)`) under `ui.section('Built-in')`, first.
  - Then the other shared rules under `ui.section('All projects')`, then each project's list under `ui.section(<project name>)`.
  - The built-in rule's id reads `S1`, followed by ` built-in` in `SpecForgeBuiltin`, replacing `S1 (built-in)`. Use `M.is_builtin`.
  - Row selection (`rows`) keeps working, and `D` / `S` keep their 018 behaviour.
- [ ] T057 [US8] Add `ui.rule_ref(id, list_key)` → `text, marks`: `id` alone, or `id .. ' built-in'` with `SpecForgeBuiltin` on ` built-in` when `rules.is_builtin({id = id, list = list_key})`. Check `rules.is_builtin`'s signature and pass what it needs. Use it in:
  - `lua/specforge/policy.lua` `M.block` / `M.lines` (rule ids)
  - `lua/specforge/audit.lua` `row_text` (T053's ` · <rule id>`)
  - `lua/specforge/dashboard.lua`'s `Judge replied to … with <id>` line (line ~786)
- [ ] T058 [US8] In `tests/readable.lua`, add **U16**:
  - The rules view with S1, S2 and P1 shows `Built-in` (S1, with `built-in` in `SpecForgeBuiltin`), then `All projects` (S2), then `proj` (P1).
  - An inbox judge line naming S1, an audit row with S1 and the dashboard's `Judge replied … with S1` each carry the ` built-in` tag in `SpecForgeBuiltin`.
- [ ] T059 [US8] Run `tests/judge_rules.lua` and update the assertions on `S1 (built-in)` to the new form.

**Checkpoint**: U16 passes.

---

## Phase 11: Polish and cross-cutting

- [ ] T060 [P] Add **Q-live-019** to `tests/herdr_live.lua`, after Q-live-017, against the isolated server:
  - `workspace create --cwd <tmp> --label q019`, then `tab create --workspace <id>`.
  - The snapshot's `tabs[]` for that workspace has entries with `number` and `label`, and the new tab has `label == tostring(number)`.
  - `tab rename <tab_id> "stats impl"`: the same tab now has `label == "stats impl"` and the same `number`.
  - Close the workspace.
  Add Q-live-019 (Feature 019, research R3) to the header comments of `tests/herdr_live.lua` and `tests/herdr_live.sh`.
- [ ] T061 [P] In `README.md`, in `## Usage`:
  - Describe `vim.g.specforge.ui.preset` (`'herdr'`, the default, or `'colorscheme'`) and `vim.g.specforge.inbox.question_lines` (default 40), and say that every SpecForge highlight group can be overridden, with the list in `?` → Colours.
  - Describe the judge header line and that a question found by the judge shows in every SpecForge tab, where every key works and only the judge's tab replies automatically.
  - Replace the paragraph that mentions `S1 (built-in)` with the new `S1 built-in` wording.
- [ ] T062 [P] Update the header comment of `lua/specforge/ui.lua` (the groups table), of `lua/specforge/judgelock.lua` (the holder file, Feature 019 R9) and of `lua/specforge/inbox.lua` (follows, Feature 019 R10), each in the style of the existing comments.
- [ ] T063 Re-read the 016–018 line list in spec.md Context and check that each line renders with its style in a live dashboard. Fix any line that was missed in `lua/specforge/dashboard.lua`, `lua/specforge/inbox.lua` or `lua/specforge/rules.lua`.
- [ ] T064 Check the performance goal in plan.md: in `tests/readable.lua`, time `dashboard` `build()` with 10 registered synthetic projects and 30 features at 120 columns, using `vim.uv.hrtime` and the median of 5 runs. Print it as a note, and fail above 50 ms, which leaves headroom for CI noise around the 20 ms goal.
- [ ] T065 Run `sh tests/offline.sh` and `sh tests/herdr_live.sh`. Everything passes, U1–U20 and Q-live-019 included (SC-010).
- [ ] T066 Enable **U12** in `tests/readable.lua`: agent text containing `──── X ────`, `[t] reply` and `▌` gets no `SpecForgeSection`, `SpecForgeKey`, `SpecForgeRule` or band mark beyond the band its message gets as a whole. Run it.
- [ ] T067 Create `specs/019-readable-ui-and-help/verification.md` in the style of `specs/018-judge-and-rules-correctness/verification.md`:
  - The automated checks, with the commit.
  - A dogfooding table for steps D1–D7 of quickstart.md, left for the maintainer. D1 records the agreed colour values.
  - Empty Review 1 and Review 2 sections.
  - The best-effort note (tab names renamed by hand, spec Assumptions).

---

## Dependencies and execution order

- **Setup (T001–T002)** → **Foundational (T003–T008)** → user stories.
- **US1 (T009–T016)** comes first among the stories: the other stories place their parts inside its sections.
- **US2 (T017–T022)** needs US1's inbox parts (T011).
- **US3 (T023–T027)** needs only the foundation. T024's `VIEW_KEYS` is finalised in US6 (T044). If US6 lands later, U13 still passes, and U14 is re-run after T044.
- **US4 (T028–T036)** needs US1 (T009 and T011), for the header place and the details part. Its follows (T032–T033) are independent of US2, US5 and US6.
- **US5 (T037–T043)** needs US1 (T009).
- **US6 (T044–T050)** needs the foundation (T006). It touches the same render functions as US1 and US2, so run it after them.
- **US7 (T051–T055)** needs US1 (T011) and US6 (T046's key line placement).
- **US8 (T056–T059)** needs US1 (T013) and US7 (T053, for the audit rule id).
- **Polish (T060–T067)** comes after all the stories. T060, T061 and T062 can run in parallel.

Story order by priority: US1 → US2 → US3 → US4 (all P1) → US5 → US6 → US7 (P2) → US8 (P3).

## Parallel opportunities

- Foundational: T004, T005 and T006 are separate functions in one file. Write them one after another, but test them together (T008).
- US1: T012 (audit), T013 (rules) and T014 (usage) are different files: run them in parallel after T009–T011.
- US3: T026 (README) runs in parallel with T023–T025.
- US4: T028–T029 (judgelock) can run in parallel with T030's header formatting if `judgelock.holder` is stubbed first.
- US6: T047 (rules, audit, usage, vocabulary) and T048 (reader) are different files: run them in parallel.
- Polish: T060, T061 and T062 run in parallel.

Example (US1, after T011):

```text
T012 audit.lua separators     ┐
T013 rules.lua separators     ├─ in parallel
T014 usage.lua separators     ┘
→ T015 U1–U3, U8 → T016 suites green
```

## Implementation strategy

1. **MVP = Setup + Foundational + US1 + US2.** Every view is split into parts, and the decision stands out in the inbox. That is the largest readability gain (P1, P7, P9) and can be dogfooded on its own (quickstart D3, D5).
2. **Next, US3 and US4**, the rest of the P1 stories: the help page (a new user's path) and the judge across tabs (D1, P12). US4 is the only behaviour change, so dogfood it with two tabs right after it lands (quickstart D4).
3. **Then US5–US7** (P2): Herdr's terms and row looks, one key style, and the judge block and audit colours. Colours are agreed with the maintainer side by side with Herdr (quickstart D1) after US5, and the values are recorded in verification.md.
4. **Then US8** (P3), followed by Polish, the full suites and the verification record. Reviews follow constitution VI: at most two.

# Verification: Human Inbox

## Implementer record (T028, T029)

**Tested state:** the implementation of T001–T030 on branch `006-inbox`, on top of `a31775b`, committed as `feat(006): human inbox`. The runs below were made on that working tree just before the commit. The commit's hash is recorded under "Tested commit" below.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, Herdr 0.9.5 (protocol 22), Spec Kit 1.4.0.

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/observer.lua` | 29 passed, 0 failed |
| `nvim --headless --clean -l tests/reader.lua` | 46 passed, 0 failed |
| `nvim --headless --clean -l tests/agents.lua` | 18 passed, 0 failed |
| `nvim --headless --clean -l tests/workspaces.lua` | 14 passed, 0 failed |
| `nvim --headless --clean -l tests/inbox.lua` | 10 passed, 0 failed, in each of 4 consecutive runs on the final tree (3 alone, 1 in `tests/offline.sh`) |
| `tests/offline.sh` | probe blocked; 29 + 46 + 18 + 14 + 10 passed, about 2 minutes |
| `tests/herdr_live.sh` | `herdr_live: Q-live-005 ok`, `herdr_live: Q-live-006 ok`, `herdr_live: ok (0.9.5)`, isolated `HOME` |

**Tested commit:** `013812e` (`feat(006): human inbox`), whose tree is the one the runs above were made on.

**Isolation checks:**
- `tests/inbox.lua` sets its own `HERDR_SOCKET_PATH`, `XDG_STATE_HOME` and an empty `HERDR_PANE_ID` before loading SpecForge. The audit files go under that temporary state folder and are removed with it.
- Every screen in `tests/inbox.lua` is synthetic. No real agent output is committed (T030).
- Q-live-006 runs `tests/fixtures/fake_agent.sh` in a workspace of the isolated headless server under `LIVE_TMP`. The maintainer's own Herdr session was not contacted.
- `git grep -n -i claude -- lua/ ':!lua/specforge/provider.lua'` (with `--untracked` before the commit) shows only `lua/specforge/adapters/claude.lua` and the default mapping `M.DEFAULT_ADAPTERS = { claude = 'claude' }` in `lua/specforge/inbox.lua` (T030, constitution VII, FR-007).

**Requirement map:**

| ID | Check |
| --- | --- |
| FR-001 | I1 (section above the projects, every field, oldest first; the view lists the same items), I7 (skipped last, `~`) |
| FR-002 | I1 (appear and disappear within 2 s, also with the inbox view open; the dashboard buffer survives) |
| FR-003 | I2 (question labelled "reported by the agent", numbered choices, the last 15 lines of context marked "not stored"; no context in any stored file) |
| FR-004 | I3 (one confirmation naming agent and answer; cancel and Escape send and record nothing), I6 (no confirmation offered when not understood) |
| FR-005 | I4 (unblocked, seq bumped, terminal replaced, another question, pane closed, Herdr stopped: nothing sent, notice, refused record; a spinner-only change sends), I3 (only the item's pane receives input) |
| FR-006 | I5 (`not_confirmed` after `confirm_ms` with the "press f" notice and no resend; `confirmed` when the agent leaves `blocked`) |
| FR-007 | A1 (presets), I6 (unknown kind, `claude = false`, a raising adapter, an unread screen: only skip and open the pane), T030 grep |
| FR-008 | I7 (skip moves last and sends or records nothing; a new episode and a follow-up question with no Herdr event both unskip within 2 s; `f` sends only `pane.focus`) |
| FR-009 | I8 (one entry per sent or refused answer with every field; `authorized_by = developer`, `via = inbox`; an unwritable audit trail sends nothing), I3 (20 confirmed entries) |
| FR-010 | I8 (`ghp_` token, `api_key=`, PEM block, escape sequence and a typed `sk-` token never stored; 700 characters cut to ≤ 500 with `shortened`; files 0600, folder 0700), I2 (context never stored) |
| FR-011 | I8 (the view newest first, filtered by project with `L` on a project row and by feature with `L` on a feature row; an unreadable line counted) |
| FR-012 | A1 (spinner, plain question and empty screens not understood by `claude`), I6 |
| FR-013 | Q-live-006 (`pane.read` and `pane.send_input` on Herdr 0.9.5; `agent_blocked`, `invalid_key`, `pane_not_found`), `herdr.lua` allow-lists |
| FR-014 | I9 (the inbox view shows 004's reason; the dashboard still lists projects; the audit view opens; closing the dashboard closes both views), observer, reader, agents and workspaces suites unchanged |
| SC-001 | I1 |
| SC-002 | I3 (a choice in 2 keystrokes, free text in 3 plus the text; 10 of 10 runs each, only the intended pane) |
| SC-003 | I4 |
| SC-004 | I3, I4, I6, I7 (`server.inputs` checked in each), and `pane.send_input` is an action method (`herdr.act` needs the live token) |
| SC-005 | I8 |
| SC-006 | I6 |
| SC-007 | Dogfooding (T032), passed 2026-12-04; see below |

**Deviations from the task text, for the reviewers:**
- **Agents outside every project.** `agents.build` also returns `outside_views`, so a blocked agent outside every registered project is listed too, with feature "feature unknown" and no project. Its audit records go to `unregistered.jsonl` (data model).
- **`inbox.update(views, placement)`.** `placement` maps a pane ID to `{project, feature}`; the dashboard builds it from the 004 placement in `M._feed_inbox`.
- **What is checked before a send.** The fingerprint compared just before sending is the one the developer saw when choosing. The 1-second re-read may refresh the item while the confirmation is open, and that must not move the check to the new question (R3).
- **One answer at a time.** While an answer is being checked or sent, another is refused with "Another answer is being sent". While the delivery watch of an episode is running, a second answer to the same episode is refused with "An answer was just sent. Waiting for …". After `not_confirmed`, answering is possible again.
- **Notices not listed in the contract.** "Not sent: <agent> has ended." (`ended`), "Not sent: Herdr is not available." (`herdr_unavailable`), "Not sent: adapter produced unsafe input." and "Not sent: adapter <name> failed." The others are as listed.
- **Context lines** are sanitized by the inbox's own display function, which keeps indentation and cuts each line at 200 characters. `agents.sanitize` collapses whitespace and cuts at 80, which suits names, not output.
- **Choice answers** are recorded as `answer = {kind = "choice", id, value = <label>}`. The extra `id` lets the audit view show `"1 Yes"` as in the contract.
- **Presets** are found by their file in `lua/specforge/adapters/`, so no preset list in the core names a vendor.
- **The `line` preset's input line** must end with `>`, `:`, `?` or a bracket containing a slash (`[y/n]`, `(y/N)`), so a spinner line ending in `)` is not taken as a prompt.
- **Q-live-006 idle state.** After the answer, Herdr 0.9.5 shows the fake agent, which reported `idle` in an unfocused pane, as `done` (completion not yet seen). The check accepts `idle` or `done` with a higher `state_change_seq`. The delivery watch treats both as "left blocked".
- **I8 unwritable trail.** A folder with mode 0500 still lets SpecForge append to a project's existing file, so the test also makes that file 0400. Either one alone stops the send for a file it affects.
- **`f` in the inbox view** calls `dashboard.focus_pane`, the function the dashboard's `f` now uses too.
- **`tests/support.lua`** gained `SPECFORGE_ONLY=<text>` to run selected cases while debugging. It changes nothing when unset.

**Expected limitations (stated before review):**
- **R3 send race.** A change in the few milliseconds between the last check and `pane.send_input` is not detected.
- **R4 recognition.** The `claude` preset is built from synthetic copies of its menus. Whether a number key submits at once or needs Enter is confirmed in dogfooding (T032). Menus it cannot read fall back to "open the pane".
- **R9 masking** is best-effort: a secret with no recognizable shape is not masked. The long-run rule may also mask harmless long strings that mix letters and digits, such as long paths without dots.

## Dogfooding (T032)

**When and how:** 2026-12-04. The maintainer ran it together with Claude, following the [quickstart](quickstart.md), on their own Herdr 0.9.5 session with Claude Code 2.1.335. The agents were in two throwaway feature workspaces created with `n` and `A` (`007-dogfood-choice` and `008-dogfood-permission`). Neovim loaded SpecForge from this worktree. The maintainer's Claude Code runs in auto mode, so the 008 agent was switched to the default "ask first" mode for that session only, to get permission prompts.

**R4 confirmed:** a number key alone answers both a permission menu and a multiple-choice question. "Type something" takes its number, then the text, then Enter. The `claude` preset's steps are unchanged.

**What was checked, and passed (first run, then a full repeat on the fixed code):**
- `Inbox (2)` appeared with one line per waiting agent, oldest first, and each feature row read `agents: 1 blocked`.
- A choice was answered by number. The audit trail recorded `"2 Green"`, then `"1 Spring"`, and Claude received each.
- Two permission prompts were answered with `1`. The commands (`rm dogfood.txt` and `touch again.txt`) ran, and each was recorded `confirmed`.
- Typed answers went in with `t`: `Zorbax`, then `Qulible`, and Claude received each as typed.
- The delivery watch showed its "waiting for claude" notice, then confirmed each answer.
- `L` on the 007 and 008 project rows showed only that agent's answers, newest first.
- A multi-select menu fell back to "open the pane", and `f` opened it.
- Agents left idle for about two minutes never came back into the inbox.

**Findings, all fixed during dogfooding:**

| ID | Finding | Fix | Commit |
| --- | --- | --- | --- |
| F1 | The dashboard's key hints were one line, cut at the window width, so `[L] audit` and `[q] close` were hidden. | Two hint lines. | `a0be6b6` |
| F2 | Claude Code's newer permission layout (a tip line, dashed rules round the command, no box) made the preset take the tip and the rules as the question, and the dashboard line did not show the command. | Rule and `Tip:` lines are left out, and a "Do you want to …?" prompt reads up to its border, so the command is in the question. The dashboard and inbox lines join the question's lines with ` · `. New A1 fixture. | `a0be6b6` |
| F3 | Blank context lines showed as `--` (LazyVim's `list` option on trailing spaces). | `list` off in the inbox and audit views; runs of blank lines shown as one. | `a0be6b6` |
| F4 | The confirmation said "Send to claude", which does not say which agent when several run. | Prompts name the feature when it is known, otherwise the kind (`inbox.who`). | `a6824a3`, `a222599` |
| F5 | A multi-select menu was offered as "1–6 answer", but there a number only ticks a box. | The preset does not understand a menu whose options are check boxes; the item falls back to "open the pane". New A1 fixture. | `3ab99ca` |
| F6 | 40 lines of context showed long stretches of older conversation. | `context_lines` defaults to 15 (maintainer's choice). | `3120510` |
| F7 | With Claude Code, Herdr's `recent` source returned older scrollback, not the lines above the question. | The context is the 15 lines just above the question on the `visible` screen. It is read again when the question changes. | `0adbe52`, `c0bbe53` |
| F8 | For a question that was not read, a cut of the screen was noise (the maintainer's call). | Such items show only the question-not-read line and the keys `s` and `f`, with no screen text. | `c0bbe53` |

After each fix, the five offline suites passed (29 + 46 + 18 + 14 + 10).

**Observed, not changed:**
- Once, the same animals question was briefly not read, because the screen SpecForge got ended above the menu. A later re-read read it. The fallback offered only skip and open the pane, so nothing unsafe was possible. This is the best-effort recognition stated in FR-012 and R4.
- `L` on the main `specforge` row shows no entries for these answers, because each feature worktree is registered as its own project (005). Their answers are under the worktree's project.

**Follow-up for the UI colour pass (005 F1):** in the inbox view, colour the agent's own text (question, choices and recent output) differently from SpecForge's own lines (maintainer, 2026-12-04).

**Deviations this adds, for the reviewers:** FR-003's context comes from the `visible` screen, not `recent` (F7), and is not shown when the question was not read (F8). `context_lines` defaults to 15, not 40 (F6). Research R4 has a note on the change.

## Independent Review 1

_Not yet done._

## Independent Review 2

_Not yet done._

## Maintainer decision

_Pending._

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

**Reviewer:** an independent agent with no access to the implementer's reasoning. It judged only against spec.md, plan.md, research.md, data-model.md, the three contracts, quickstart.md, tasks.md, verification.md and the constitution. Its probes used the fake Herdr server from `tests/support.lua` on sockets under `/tmp/sfr1-006-*`, with their own `XDG_STATE_HOME` and `HOME` and an empty `HERDR_PANE_ID`. The only real Herdr it ran was the isolated `tests/herdr_live.sh`. It did not use the network or change the repository, and it removed its temporary folders.

**State reviewed:** `ed32e8c` on `006-inbox`, clean tree (the implementation, the dogfooding fixes F1–F8 and the dogfooding record). Runners, 2026-12-04:
- observer 29, reader 46, agents 18, workspaces 14: all passed;
- inbox: 10 passed, in each of 3 runs and a 4th inside `tests/offline.sh`;
- `tests/offline.sh`: probe blocked; 29 + 46 + 18 + 14 + 10 passed;
- `tests/herdr_live.sh`: `Q-live-005 ok`, `Q-live-006 ok`, `ok (0.9.5)`.

**Requirements:**
- **Met:** FR-001 to FR-013 (FR-003 with the F8 deviation, see L4; FR-010 and FR-012 best-effort, see L1–L3), SC-001 and SC-003 to SC-007.
- **Not met:** FR-014, because an inbox answer breaks a running 005 action (B1). SC-002 is 3 keystrokes only with a picker where Enter takes the first item (N1).

Checks that held up:
- **Nothing is sent without a confirmation.** `pane.send_input` is reached only through `herdr.act` with the live token. Cancel, Escape, closing the dashboard while the confirmation is open, and an item that was not understood all send and record nothing.
- **The re-check before sending** compares pane, `terminal_id`, kind, session, `state_change_seq` and still blocked against a fresh snapshot. It then compares the re-read fingerprint with the one the developer saw.
- **The audit trail** is written and fsynced before the send, and a failed write stops the send.
- **Input goes only to the item's pane.**
- **Step validation** refused all of these: 5 steps, 2,001 characters, ESC, DEL, `F1`, `ab`, and a keys map. There is no automatic resend.
- **What is stored:** context is never stored. Escape codes and C1 CSI are removed. `ghp_`, `sk-`, long mixed runs and `token=` are masked.
- **File modes:** 0700 for the folder and 0600 for the files.
- **Malformed Herdr replies** are handled safely.
- **Lifecycle:** closing the dashboard closes the views, stops the timer and the watches, and clears the items.
- **Vendor-agnostic rule:** it holds.
- **R3** behaves as stated.

**Blockers**
- **B1: an inbox answer breaks a running 005 action (FR-014; the 005 token rule).**
  - **Cause:** `herdr.begin_action` kept one global token, and a new action took it over. An inbox answer during a 005 start (which can wait up to 15 s in its `agent.start` retry) made the 005 action's next `herdr.act` raise.
  - **Probe P1c:** `new_feature` with an agent, `busy_starts = 6`, and an inbox answer after the first `agent.start`. The answer was `sent`. The 005 outcome was `partial`, with `step internal: action method without the live action token: agent.start`. The worktree was created but no agent was started.
  - **The reverse direction (P1b):** a `begin_action` during a 3-step free-text answer cut the answer after its first key.

**Limitations**
- **L1:** the `claude` preset counts any numbered list of 1., 2., … near the bottom as a menu, even with no `❯` cursor.
- **L2:** an option starting with "Other" turns on free text. `t` would send that option's number, which answers at once (R4), and the text would land wherever came next.
- **L3:** masking gaps (R9): `Authorization: Bearer …`, `X-Api-Key: …` (the `api-key` key), URL credentials `https://u:p4ss@host`, and the key `pass`.
- **L4:** F8 deviates from FR-003. An item whose question was not read shows no context. This needs the maintainer's acceptance, or an amendment to FR-003.
- **L5:** a transient misread changes the fingerprint and clears a skip. This is benign.

**Notes**
- **N1:** the confirmation is `vim.ui.select({'Send','Cancel'})`, not the `y`/`n` of R10 and the quickstart. With stock Neovim it takes `1<CR>`.
- **N2:** `check_steps` uses `%c`, which misses UTF-8 C1 controls and U+2028 in typed text. The stored copy was cleaned, but the pane got the raw text.
- **N3:** with Herdr not live, `1`–`9` still open a confirmation on the hidden stale item. Confirming then gives a safe `refused: herdr_unavailable`.
- **N4:** `answer.id` is stored without `clean` and `mask`.
- **N5:** a step with `keys = {}` and no text passes `check_steps`.
- **N6:** a `pane.send_input` reply of the wrong type is recorded as `send failed: invalid`, although the outcome is really unknown, as with `transport`.

**Deviations:** all those listed above are acceptable. F8 needs the maintainer's explicit acceptance (L4). R3, R4 and R9 are accurate as stated.

**Verdict:** changes needed. B1 must be fixed, and Review 2 should check it with a regression test.

### Fixes after Review 1

- **B1:**
  - `herdr.begin_action` now returns nil, with the running action's name, while another action holds the token. A token older than 2 minutes is taken as lost (`herdr.action_running`).
  - The inbox refuses an answer while a feature action runs: notice "Not sent: a feature action is running; answer when it reports back.", outcome `busy`, nothing recorded. It checks after Send, and again just before the `authorized` record, with nothing able to run in between.
  - The dashboard gate refuses 005 actions while an answer is being sent (`inbox.sending()`).
  - `run_co` reports a failed first step with "another action is running" if it cannot take the token.
  - Regression checks were added to I4, in both directions: a held 005 token refuses the answer with nothing sent or recorded, and a `begin_action` during an answer returns nil while every step is delivered.
  - The 006 Herdr contract states the one-action-at-a-time rule.
  - Runs after the fix: `tests/offline.sh` 29 + 46 + 18 + 14 + 10 passed (probe blocked); `tests/herdr_live.sh` `Q-live-005 ok`, `Q-live-006 ok`, `ok (0.9.5)`.

### Decisions and fixes for the rest of Review 1

The maintainer accepted the recommendations on 2026-12-04:
- **L1, fixed:** the `claude` preset reads a numbered list as a menu only when one option has the cursor (`❯` or `>`). A1 now checks that a plain list is not read as a menu.
- **L2, fixed:** only "Type something" turns on free text. An "Other …" option is an ordinary choice. Checked in A1.
- **L3, fixed:** masking now also covers:
  - `Bearer` and `Basic` credentials of at least 8 characters that look like one (a digit, `=+/`, or mixed case), so "bearer token" or "basic setup" stay unmasked;
  - URL passwords (`scheme://user:[masked]@host`);
  - the keys `api-key` and `authorization`;
  - `pass` as a word of its own (`pass`, `db_pass`), not `passed` or `compass`.

  I8 adds a Bearer credential and a URL password to the screen and checks that neither is stored.
- **N2, fixed:** `check_steps` refuses C1 controls and U+2028/U+2029 in text. Checked in I6.
- **N3, fixed:** with Herdr not live, `1`–`9` and `t` say "Not sent: Herdr is not available." and offer no confirmation. There is no separate test: the item is hidden in that state, and the send path's `herdr_unavailable` refusal is covered by I4.
- **N5, fixed:** a step with no keys and no text is refused. Checked in I6.
- **N6, fixed:** a `pane.send_input` reply of the wrong shape is recorded as `send_failed` with error `unknown_reply`, with the notice "Herdr's reply was not understood; the outcome is unknown". The audit view shows `outcome unknown: …` for it and for `transport`.
- **L4, accepted:** an item whose question was not read shows no screen text (F8, the maintainer's decision). This is a recorded deviation from FR-003.
- **L5, accepted:** a transient misread can clear a skip.
- **N1:** research R10 and quickstart I3 now describe the Send/Cancel confirmation.
- **N4, accepted:** `answer.id` is stored as the adapter gives it. The presets give only digits and `y`/`n`.

Runs after these fixes: `tests/offline.sh` 29 + 46 + 18 + 14 + 10 passed (probe blocked), `inbox.lua` 10 passed in 2 more runs on its own, and `tests/herdr_live.sh` `Q-live-005 ok`, `Q-live-006 ok`, `ok (0.9.5)`.


## Independent Review 2

**Reviewer:** an independent agent, under the same rules as Review 1. It used the fake Herdr from `tests/support.lua` on sockets under `/tmp/sfr2-006-*`, with its own `XDG_*` and `HOME` and `HERDR_PANE_ID` unset. The only real Herdr it ran was the isolated `tests/herdr_live.sh`. It did not change the repository, and it deleted its temporary folders.

**State reviewed:** `8a0ef06` on `006-inbox`, clean tree, together with `git diff ed32e8c..8a0ef06`. Runners, 2026-12-04:
- `tests/offline.sh`: probe blocked; 29 + 46 + 18 + 14 + 10 passed;
- `tests/inbox.lua`: 10 passed in each of 2 more runs on its own;
- `tests/herdr_live.sh`: `Q-live-005 ok`, `Q-live-006 ok`, `ok (0.9.5)`.

**B1: confirmed fixed, in both directions.** Both I4 regression checks pass. The reviewer also ran these probes:
- **P1c:** an inbox answer during a 005 start with an agent (`busy_starts = 6`). The answer was `busy`: nothing was sent and nothing was recorded. The 005 action finished `ok` and released the token. A later answer was `sent`.
- **P1b:** a `begin_action` during a 3-step free-text answer returned `nil, 'inbox.answer'`, and all 3 steps arrived (`sent`).
- **Gate:** while an answer was being sent, the dashboard's `n` asked nothing and sent nothing.
- **Reverse direction:** while an answer held the token, `workspaces.start` failed with "another action is running (inbox.answer)" and ran no step.

**Review 1 fixes:** L1, L2, L3, N2, N3, N5, N6 and N1 all hold. The reviewer also checked:
- **L3:** what is masked: Bearer and Basic credentials, including `Proxy-Authorization`; `X-Api-Key`; `api-key=`; URL passwords (`https`, `postgres`); and `pass`, `db_pass` and `DB_PASS`. What stays unmasked: `bearer token`, `basic setup`, `compass`, `tests passed: 3`, `ssh://git@…` and `localhost:3000/a@b`.
- **N2:** U+0085, U+009B, U+2028, U+2029, TAB and DEL are refused, while é, ő, NBSP and emoji are accepted.

**Requirements:** FR-001 to FR-014 and SC-001 to SC-007 are met. FR-014 is now met because B1 is fixed. The accepted deviations are L4 (F8), L5 and N4. FR-010 and FR-012 are best-effort.

**New findings**
- **R-L1: closing the dashboard while an action request is in flight leaves the action token held for up to 2 minutes.** This is a regression from the B1 fix.
  - **Cause:** `herdr.stop()` cancels in-flight requests without calling back, so `end_action` never runs.
  - **Effect after reopening:** answers are refused as `busy` with a misleading notice, and 005 actions fail with "another action is running". The 2-minute rule clears it.
- **R-L2: residual masking gap.** With another scheme (`Authorization: Token abc123def456`), or with an all-lowercase credential (`Bearer abcdefghijklmnop`), only the scheme word is masked. This is best-effort; long runs that contain digits are still caught.
- **R-N1:** `contracts/adapter.md` and research R9 were not updated for L1, L2 and L3:
  - the contract still says "other" turns on free text, and does not mention the cursor;
  - R9 does not list the new masking rules.
- **R-N2: over-masking, the safe direction.** `Use Basic Authentication here` becomes `Use Basic [masked] here`, and `pass: 42` becomes `pass: [masked]`.
- **R-N3 (uncertain):** `>` counts as a cursor. An echoed `> 1. do X` / `2. do Y` near the bottom could be read as a menu. The Send/Cancel confirmation still shows the choice.
- **R-N4 (synthetic trigger only):** if anything raised inside the send callback, `sending` would stay true until the dashboard closes, and that would also block 005 actions. It was reproduced only by making `audit.append` raise; the real `append` is fully guarded.

**Verdict:** accept. Recommended before the merge, but not required:
- fix R-L1;
- update `contracts/adapter.md` and research R9 (R-N1).

R-L2, R-N2, R-N3 and R-N4 can be accepted as limitations.

### Decisions and fixes after Review 2

The maintainer decided on 2026-12-05 (`e2337d3`):
- **R-L1, fixed:** `herdr.stop()` now releases the action token, because a cancelled request never calls back. Checked at the end of I4.
- **R-N1, fixed:** `contracts/adapter.md` now states for the `claude` preset that the cursor is required, that multi-select menus are not understood, that a number key alone answers (R4), and that only "Type something" turns on typed text. Research R9 lists the masking rules added after Review 1.
- **Accepted as limitations:** R-L2, R-N2, R-N3 and R-N4.

Runs after these fixes: `tests/offline.sh` 29 + 46 + 18 + 14 + 10 passed, run twice; `tests/herdr_live.sh` `Q-live-005 ok`, `Q-live-006 ok`, `ok (0.9.5)`.

## Maintainer decision

**Accepted** by the maintainer on 2026-12-05, after dogfooding (T032), Review 1 and Review 2. The final tested state is `e2337d3`. These limitations are approved:
- Review 1 L4: a question that was not read shows no screen text, only "press f" (F8, a recorded deviation from FR-003).
- Review 1 L5: a transient misread can clear a skip.
- Review 1 N4: `answer.id` is stored as the adapter gives it.
- Review 2 R-L2 and R-N2: masking is best-effort (FR-010). It misses some `Authorization` schemes and all-lowercase credentials, and it masks some ordinary words after `Basic`/`Bearer` and the `pass` key.
- Review 2 R-N3: `>` counts as a menu cursor, so a quoted numbered list could be read as a menu. The Send/Cancel confirmation still shows the choice.
- Review 2 R-N4: an error raised inside the send callback would block actions until the dashboard closes. This was seen only with a deliberately broken `audit.append`.
- Follow-up for a later slice: the UI colour pass, including a separate colour for the agent's own text in the inbox view.

No third review. The branch is merged into `main`.

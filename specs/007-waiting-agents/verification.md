# Verification: Waiting Agents & Reply Rules

## Implementer record (T042, T043)

**Tested state:** the implementation of T001–T044 on branch `007-waiting-agents`, on top of `62e473f` (the 007 documents), committed as `feat(007): waiting agents and continue policy`. The runs below were made on that working tree just before the commit.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, Herdr 0.9.5 (protocol 22), Spec Kit 1.4.0.

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/observer.lua` | 29 passed, 0 failed |
| `nvim --headless --clean -l tests/reader.lua` | 46 passed, 0 failed |
| `nvim --headless --clean -l tests/agents.lua` | 18 passed, 0 failed |
| `nvim --headless --clean -l tests/workspaces.lua` | 14 passed, 0 failed |
| `nvim --headless --clean -l tests/inbox.lua` | 10 passed, 0 failed, unchanged (FR-017) |
| `nvim --headless --clean -l tests/waiting.lua` | 10 passed, 0 failed, in each of 3 consecutive runs on the final tree (2 alone, 1 in `tests/offline.sh`) |
| `tests/offline.sh` | probe blocked; 29 + 46 + 18 + 14 + 10 + 10 passed, about 1 minute |
| `tests/herdr_live.sh` | `herdr_live: Q-live-005 ok`, `Q-live-006 ok`, `Q-live-007 ok`, `herdr_live: ok (0.9.5)`, isolated `HOME` |

**Tested commit:** `28db052` (`feat(007): waiting agents and continue policy`), whose tree is the one the runs above were made on.

**Isolation checks (T044):**
- `tests/waiting.lua` sets its own `HOME`, `HERDR_SOCKET_PATH`, `XDG_STATE_HOME` and an empty `HERDR_PANE_ID` before loading SpecForge. It uses the fake server, `tests/fixtures/fake_labeller.lua` and `tests/fixtures/fake_provider.sh`. No real model provider is called.
- Every screen in `tests/waiting.lua` is synthetic. No real agent output is committed.
- Q-live-007 runs `tests/fixtures/fake_waiting_agent.sh` in a workspace of the isolated headless server under `LIVE_TMP`. The maintainer's own Herdr session was not contacted.
- **Vendor names:** `git grep -n -i claude -- lua/ ':!lua/specforge/provider.lua'` (with the new files added with `git add -N`) shows only `lua/specforge/adapters/claude.lua` and the default mapping `M.DEFAULT_ADAPTERS = { claude = 'claude' }` in `lua/specforge/inbox.lua`.
- **The sent text:** `git grep -n reply lua/specforge/policy.lua` shows that the policy sends only `s.reply`, where `s` is `M.settings(...)`. That reads `vim.g.specforge.policy` on every call (line 464).
- **No file configuration:** no module under `lua/` reads policy settings from a file. W8 writes a `.nvim.lua` and a `.specforge/policy.json` into the test repository, and nothing changes.

**Requirement map:**

| ID | Check |
| --- | --- |
| FR-001 | W1 (every field, `?` against `!`, oldest first with blocked items, in the inbox view and the dashboard section), W2 (listed while the dashboard is closed; shown on opening with the waiting time from first sight), W6 (the "Policy replied to …" dashboard line) |
| FR-002 | A2 (the `generic`, `line` and `claude` presets; a raising adapter gives no item; unsafe and raising `deliver_reply` are refused) |
| FR-003 | A2 (summary, a question above the last lines, a status line, a menu, non-English), stated as best-effort in the contract |
| FR-004 | W1 (working: gone within 2 s; idle ↔ done keeps the item and its time; the fallback marker without `completion_seq`), W4 (another question refuses) |
| FR-005 | W3 (one line and one confirmation naming the agent and the reply; cancel; a multi-line reply refused before the confirmation) |
| FR-006 | W3 (`authorized` read at the moment of input), W4 (question changed, worked since, replaced, working again, pane closed, Herdr stopped; a spinner-only change sends), W6 (an unwritable audit trail sends nothing) |
| FR-007 | W4 (`confirmed` when the agent works; `not_confirmed` with "press f" and no resend) |
| FR-008 | W8 (off runs nothing; four invalid settings act as off with one notice per project; files in the repository change nothing), W5 (the default reply in show mode) |
| FR-009 | W5 (`real_decision`, an invalid result, an error and a timeout with `cancel` all ask), W7 (extra fields, a `reply` field, `label = send` give `label_unknown`; the AI labeller through `fake_provider.sh`; the prompt holds only the masked question and next task in data blocks) |
| FR-010 | W5 (feature unknown, only spec and plan, all tasks checked; facts shown and stored), W6 (tasks.md checked off between the decision and the send gives `no_next_task`) |
| FR-011 | W6 (one reply per task; five in a row, then the 6th asks; a developer reply resets; still refused after a restart, from the audit trail) |
| FR-012 | W5 (show mode sends nothing; `y` sends the fixed reply as the developer's with `proposal`; one decision per episode, also after an inbox restart), W6 (switched off while labelling; busy token), W7 (only the configured reply ever reaches a pane) |
| FR-013 | W9 (one entry per reply, refusal and decision with `item`, `authorized_by` and the `policy` fields; 006 lines byte for byte), W6 (the `policy` table on automatic replies) |
| FR-014 | W9 (a `ghp_` token and escapes in a question and a labeller reason are never stored; no context stored) |
| FR-015 | W9 (`A` shows only the automatic replies; with `p` only that project's; `a` clears it) |
| FR-016 | Q-live-007 (`completion_seq`, `pane.read`, `agent.prompt` gives `agent_not_ready`, `pane.send_input` delivers the reply); no method added to `herdr.lua`'s allow-lists |
| FR-017 | W2 (Herdr stopped while the watcher runs in show mode: no item, no labeller call, no decision, and the inbox view shows 004's reason), the 001–006 suites unchanged |
| SC-001 | W1 |
| SC-002 | W3 (10 of 10 runs; one input and one confirmation; only the intended pane) |
| SC-003 | W4 |
| SC-004 | W5, W6, W7 |
| SC-005 | W5 (nothing sent in show mode), W6 (a real decision sends nothing), W8 (off: no labeller, `provider.running_count()` 0) |
| SC-006 | W9 |
| SC-007 | Dogfooding (T046), not yet done |

**Known limitations, stated for dogfooding:**
- **R2, `completion_seq` across idle ↔ done.** The fake server keeps it, as observed on 0.9.5. Q-live-007 checks it only for an idle agent, because an unfocused agent shows as done. Without `completion_seq`, the fresh check refuses on any state change since the last update (`worked_since`), so a plain idle ↔ done flip in that fallback refuses the send.
- **R4, recognition and the `claude` markers.** The input box, the `⏺` message marker and the two-step delivery are best-effort and only synthetic. They need confirming in T046.
- **R7, `ai` latency.** A provider slower than `label_timeout_ms` (10 s) gives `labeller_timeout` and the developer is asked.
- **R9, `.nvim.lua`.** A trusted project-local `.nvim.lua` is the developer's own configuration and can set `vim.g.specforge.policy`. SpecForge itself never reads a repository file for the policy.
- **FR-003 and FR-009** are best-effort by design.

**Deviations from the task text, for the reviewers:**
- **Policy project path.** `placement` carries `main`, the main checkout from 005's `read_repo`. `policy.settings(project, main)` matches the registered checkout first, then the main checkout, so an agent in a worktree uses the project's policy. The audit file stays the checkout's own, as in 006.
- **`inbox.update(views, placement, opts)`.** `opts.background` is set by `watch.lua`. The 1-second re-read of blocked screens runs only while the dashboard feeds the inbox.
- **Handover.** `herdr.stop()` cancels requests in flight, which never call back. `inbox.handover()` (called by `watch.stop()` and when the dashboard closes) releases a send that was waiting, and starts again any first or second read of a finished turn.
- **The watcher and Git.** `watch.lua` reads Git worktrees only while Herdr is live, as the dashboard does (001 FR-008). Observer SC-004 caught the first version.
- **Escapes before reading.** `safe_read_waiting` removes escape sequences from each line before calling the adapter, so a question cannot hide behind a trailing escape (W7).
- **A menu is never waiting,** also for `generic`: a numbered option with a cursor (`❯ 1.`) below the question line means not waiting (A2).
- **The `ai` labeller's invalid output.** `provider.run` validates against the `label` schema, so invalid JSON or an extra property comes back as a provider error. That is `labeller_error`, not `label_unknown`. Either way the developer is asked.
- **A mode change while labelling** (off, or show ↔ auto) drops the decision, and nothing is recorded.
- **Decision records** carry the common item fields, `item`, and `policy` (with `facts`). The proposed reply is kept on the item for `y`, not in the record. An auto-mode send that cannot write its `authorized` record shows `asked: the audit trail cannot be written` on the item.
- **Fast event context.** `observer.feature_facts` parses tasks.md on the main loop, and `provider.validate('label')` counts characters in pure Lua, because both run from libuv callbacks.
- **Analysis findings settled:** A1 (`dashboard.is_open()` added); A2 (`provider.run` calls back with `(result, error)`, and `ai.lua` matches it); A3 (W9 writes synthetic 006-shaped records and compares their bytes); I3 (an agent that ended counts as `confirmed`, as in 006).

## Dogfooding (T046, first version)

Done by the maintainer on 2026-12-05 on the throwaway repository `sf-dogfood` (features `001-wait-a`, `002-wait-b`), with Claude Code v2.1.337, up to show-only mode. R4 is confirmed: the `claude` preset's `⏺` message marker and input box read correctly, and a reply is delivered as text, then Enter.

| Finding | What | Cause | Fix |
| --- | --- | --- | --- |
| D1 | No waiting items while the dashboard was closed | A plugin manager that loads SpecForge lazily sources `plugin/specforge.lua` after `VimEnter`, so the watcher never started | `a94f2a6`: start the watcher also when the plugin loads after `VimEnter` |
| D2 | After a restart, a decided item lost its mark | The policy rightly did not decide the same turn again, but did not show the recorded decision | `67e8790`: `history().decided` keeps the decision record and the item shows it again |
| D3 | Replies refused as `question_changed` | Claude Code writes a "※ recap" block below its message a while after the turn; read as the message's last paragraph, it hid the question | `3597c31`: a message ends at the first non-blank line at the left edge |
| D4 | `y` on an item without a proposal did nothing visible | No notice | `298a892`: `y` says why there is nothing to accept and what to press |

**The missed question.** Claude Code asked a question and then added a note below it, so the question was not the last line. The fixed reading missed it, and nothing was listed. Together with the recap refusals (D3), this led the maintainer to reject gating on fixed rules and to amend the spec on 2026-12-05 (`6659ce7`): an AI judge reads every finished turn and either applies a reply rule the developer approved or asks the developer. The rest of the dogfooding moves to T070.

## Amendment implementer record (T047–T069)

Implemented on 2026-12-05 against the amended spec (research R13–R20, judge and rules contracts).

**What changed:**
- `inbox.on_screen` (R14). The check before sending looks for the question the developer saw anywhere on the screen, with whitespace and box characters removed. A recap or a re-wrap no longer refuses; a scrolled-off question still does.
- `rules.lua` (new): the store, the learning flow and the rules view.
- `judges/ai.lua` and `judges/fixed.lua` replace `labellers/`.
- `policy.lua` rewritten for the judge: `vim.g.specforge.judge` settings, `run_judge`, the pure `decide`, the show and auto flows, and the display.
- `inbox.lua`:
  - the judged read flow (R13);
  - the learning offer;
  - `m` on a waiting item;
  - the `read by:` heading.
- `audit.lua`:
  - `rule` records and `append_shared`;
  - `judge` decision rows;
  - `A` also shows judge replies;
  - `m` on a reply row.
- `dashboard.lua`: `R` opens the rules view, and the recent-reply line reads "Judge replied … with S1".
- `provider.lua`: the `judge` schema and prompt replace `label`.

**Design notes:**
- **Masking on both sides of `on_screen`.** The judge only sees a masked screen, so its question can contain `[masked]`. `on_screen` masks the screen lines and the question alike before comparing. W9 caught this with a token inside a question.
- **One judge call per turn, also across restarts.** The judge is skipped when the audit trail already has a decision for the turn, and the recorded decision is shown again (D2). A turn the judge found not asking has no record, so after a restart it is judged again (W5).
- **"Question not read" items.** These are items where the judge's question is not on the screen. They show `question not read — press f to see the pane`, and a reply from the inbox is refused (`question_changed`), because there is no question to check.
- **The AI judge's invalid output.** `provider.run` validates against the `judge` schema, so an extra property comes back as a provider error: `judge_error`, not `judge_invalid`. Either way the developer is asked (W7).
- **`mode_changed`.** When auto mode is turned off after the decision but before the send, the turn is recorded as asked with `mode_changed`. When the mode changes while the judge is still running, nothing is recorded, as in the first version.
- **The learning offer** is not shown after `y` (accepting a proposal), only after a reply with `t` to an item the judge left to the developer.
- **Rule records** go to the project's audit file under the main checkout's key, or to `audit/shared-rules.jsonl` for the shared list. The audit view shows them as `rule · <id> <action>` rows.
- **W1's heading line** changed from `adapter: generic` to `read by: generic adapter`, as the amended dashboard contract requires. W1 is otherwise unchanged.

**Requirement map (amended FRs):**

| Requirement | Covered by |
| --- | --- |
| FR-002 (the judge decides detection when on; the adapter's reading stands on error) | W5 (cases 3, 5, 6, 9), W11 (judge-only item) |
| FR-006 (the question anywhere on the screen; same marker or no state change) | W11, W4, Q-live-007 (`on_screen` on the real `pane.read`) |
| FR-008 (settings only from `vim.g`; invalid means off with one notice; the `policy` rename) | W8 |
| FR-009 (judge input and output, at most 40 lines, kinds without replies, time limit, swappable) | W5, W7 |
| FR-010, FR-011 (facts, plan gate, one reply per task, consecutive limit, checks repeated before sending) | W5, W6 |
| FR-012 (only a rule's reply is sent; `y`; auto re-reads the rule; off stops at once) | W5, W6, W7, W10 |
| FR-013, FR-014 (judge fields, rule records, masking, no screen stored) | W9 |
| FR-018 (two lists, starter rule, offer, `m`, risky-step confirmation, rules view, invalid files) | W8, W10 |
| SC-008 (a saved rule answers 10 of 10 runs; decline saves nothing; files outside repositories; disabled or deleted never applied) | W10 |

**Runs (2026-12-05, Neovim 0.12.2, macOS):**

| Suite | Result |
| --- | --- |
| `tests/offline.sh`: observer | 29 passed |
| `tests/offline.sh`: reader | 46 passed |
| `tests/offline.sh`: agents | 17 passed, 1 failed (A8/A9, flaky, see below); 18 passed in 5 of 5 runs after the fix |
| `tests/offline.sh`: workspaces | 14 passed |
| `tests/offline.sh`: inbox | 10 passed |
| `tests/offline.sh`: waiting | 12 passed (A2, W1–W11) |
| `tests/herdr_live.sh` (Herdr 0.9.5) | Q-live-005, Q-live-006 and Q-live-007 ok |

**Flaky check fixed (pre-existing).** The agents suite's A8 "no request for a non-agent row" failed 3 times in 4, also on `6659ce7`, before this work.
- **Cause:** after the dashboard re-reads, a blocked agent is listed, and the 006 inbox re-reads blocked screens once a second. A `pane.read` could land inside the check's 200 ms window.
- **Fix (at the maintainer's request):** that check now counts every request except `pane.read`. The agents suite then passed 5 runs out of 5 (18/18 each).

**Constitution checks (T069):**
- `git grep -i claude -- lua/` (without `provider.lua`) shows only the `claude` adapter preset and the default mapping `DEFAULT_ADAPTERS = { claude = 'claude' }`.
- `inbox._send_reply` has two callers:
  - `inbox.reply`, which sends the developer's text, or after `y` the rule's current reply, read from `rules.find` and confirmed by the developer;
  - `policy.auto_send`, which sends `cur.reply` from `rules.find`, read again just before sending.
- `git grep "rules/\|\.json" -- lua/specforge/rules.lua lua/specforge/policy.lua` finds nothing: no module reads judge settings or rules from a repository path. The rules files are under `stdpath('state')/specforge/rules`.

## Dogfooding after the amendment (T070)

On 2026-12-07, on `sf-dogfood` with `judge = { projects = { [sf-dogfood] = { mode = 'show' } } }` and the `ai` judge, Claude Code on both features (`001-wait-a`, `002-wait-b`).

**Show mode (step 1).** Five turns judged; the maintainer agreed with all five.

| Turn | Judge | Maintainer |
|---|---|---|
| 001 "Done with T002. Should I continue with the next task?" | would reply S1 | `y` |
| 002 "\"Yes\" doesn't pick a file, so I still haven't written b-three…" (T003) | would ask (no rule fits) | `t` "notes" |
| 001 "T003 needs your answer first: should a-three go into scratch-a.txt or into a new notes-a.txt…" | would ask (no rule fits) | `t` |
| 002 "Done with T003. Should I continue with the next task?" | would reply S1 | `y` |
| 001 "Done with T003. Should I continue with the next task?" | would reply S1 | `y` |

Every reply was sent in two steps and confirmed. The decision was listed within seconds of the turn ending (for example, 001's T003 question was recorded 7 s after the developer's previous reply, which includes the agent's own work), well within 15 s.

**Teaching (step 2).** After each `t` the offer appeared, and the maintainer saved project rules P1 ("notes") and P2 ("all trhee goes to scratch-a.txt"). Both have `rule` records in `audit/<sf-dogfood>.jsonl`.

**Finding T1 (fixed).** The judge's question, reason and suggested kind were cut to 80 characters ("…") instead of 500, 200 and 200. `policy`'s `clean_text` and the rule prefill used `agents.sanitize`, which also caps text at an agent name's 80 characters, so both saved rules got a cut kind. `inbox.on_screen` used it too, so a question with more than 80 non-space characters could never be found on the screen. Fix: `agents.sanitize(s, max)` takes an optional limit; the judge's text uses its own limits, and `on_screen` uses none. W10's kind and a W11 check are now longer than 80 characters. waiting 12, inbox 10, agents 18 pass.

**Observation T2.** The two T003 rules overlap: each feature's answer was feature-specific ("notes" means `notes-b.txt` in 002, while 001 wanted `scratch-a.txt`), but the project list is shared by every feature of `sf-dogfood`. With both enabled, the judge can apply either to either feature. The kinds the judge suggested do not say which feature they belong to. To be weighed by the maintainer; for this run, edit or switch off one rule in the rules view (`R`) before auto mode.

The maintainer then deleted P1 and P2 (first tries) to restart step 2 from a clean list; the rules file was removed directly, so the deletion has no `rule` record.

**Second run (2026-12-07, 10:40–10:47).** Tasks reset, agents cleared and re-prompted.

- **002's agent got 001's prompt** (a slip when re-prompting), so it worked through 001's tasks inside the 002 worktree. The judge caught it on the first turn: "would ask", reason "it asks to continue, but on 001-wait-a's task list while the active feature is 002-wait-b (next is b-one); the plan doesn't match, so S1 shouldn't…". Its next two questions (T003's file choice, asked twice) were correctly left to the developer.
- **Misreading M1.** On the same agent's T004 question ("Should I continue with T004, the last task? It adds a-four to scratch-a.txt…") the judge proposed S1, although the facts still named 002's T001 (b-one) as the next task. The judge is not consistent about checking the question against the facts' next task. Show mode only; nothing was sent.
- **001's agent asked through Claude Code's choice menu** (Continue / Stop here / Type something / Chat about this), so its questions were blocked items (`!`, 006) answered with `1`; the judge does not read blocked items, by design.
- **Finding T3 (fixed).** The inbox cut every question line to 80 characters ("Should I go …"), for blocked items as well (006's `inbox.display`) and for waiting items read by the adapter. The audit trail kept the whole question. Now each line keeps up to 500 characters, and the detail view wraps question lines at the window width.
- **Finding T4 (fixed).** The save offer appears right after a typed reply is sent, with `Save as a rule…` first, so an Enter pressed while it opened started the save flow; the maintainer saved P1 ("Let's append it") without meaning to. `Not now` is now first (contracts/rules.md updated).
- **Finding T5 (deferred to the UX slice, F1).** In the inbox detail view the agent's question, SpecForge's headings, the judge lines and the keys all look the same, so it is hard to see where the question starts and ends. The question should stand out (bold or a highlight).

After this run, both worktrees and the project rules were reset again.

**Third run (2026-12-07, 10:52–10:56), show mode, done entirely from SpecForge.** Both agents were told to ask in plain text. Both features were finished correctly (001: `scratch-a.txt` a-one…a-four; 002: `scratch-b.txt` b-one, b-two, b-four and `notes-b.txt` b-three).

| Agent | Question | Judge | Maintainer |
|---|---|---|---|
| 001 | Next up is T002… Shall I go ahead? | would reply S1 | `t` "Yes, go ahead" |
| 001 | Shall I continue? If yes, which file should it go into? (T003) | would ask (S1 covers only yes/no) | `t` "go o stratch-a.txt", saved as P1 |
| 001 | Next up is T004, the last task… | would reply S1 | `y` |
| 002 | Next is T002… Should I continue? | **no decision recorded** | `t` "Yes go ahead" |
| 002 | Next is T003, which needs a choice from you… | would ask | `t` "notes-b.txt", saved as P2 |
| 002 | Next is T004, the last task… | would reply S1 | `y` |
| 002 | Nothing is committed yet. Do you want me to commit these changes? | would ask (out of the plan, no rule) | `t` "dont commit, this was just a test" |

Agreement: 6 of 6 judged turns, including the commit question correctly kept from S1.

- **Open finding T6.** 002's first question has no `decision` record, so the judge's result for that turn was never recorded (not even `judge_error` or `judge_timeout`). The developer replied about a minute after the turn ended. Cause not yet known.
- **Observation T2 again.** P1 ("go o stratch-a.txt") and P2 ("notes-b.txt") have near-identical kinds ("asks the developer to choose between options the plan lists…") and feature-specific replies, and both sit in the project list shared by both features. In auto mode either could answer either feature's T003.

**Before auto mode** (maintainer's go-ahead): P1 and P2 were edited through `rules.update`, so each edit has a `rule` record. Each kind now names its feature ("In feature 001-wait-a only: asks which file a-three goes into…" → "Put a-three into scratch-a.txt."; the same for 002-wait-b → "Put b-three into notes-b.txt."). The worktrees were reset and the mode set to `auto`.

**Auto mode (step 3, 2026-12-07, 11:02–11:04).** Both agents ran from start to finish with no developer reply until the end:

| Agent | Question | Judge (auto) |
|---|---|---|
| 001 | Should I continue with T002…? | replied S1 |
| 001 | Next is T003…: should a-three go into…? | replied P1 "Put a-three into scratch-a.txt." |
| 001 | Should I continue with T004, the last task…? | replied S1 |
| 001 | The changes aren't committed yet. Should I commit them? | asked (no rule); developer said no |
| 002 | The next one is T002… Should I continue? | replied S1 |
| 002 | Should I continue? If so, should b-three go into…? | replied P2 "Put b-three into notes-b.txt." |
| 002 | The last one is T004… Should I…? | replied S1 |
| 002 | Do you want me to commit these changes? | asked (no rule); developer said no |

Six replies sent by the judge, each a rule's exact reply, each rule applied only in its own feature; both out-of-plan commit questions left to the developer. Results correct: 001 `scratch-a.txt` a-one…a-four; 002 `scratch-b.txt` b-one, b-two, b-four and `notes-b.txt` b-three. Each judged reply followed the previous one by 8–12 s, which includes the agent's own work, so the judge stayed well within 15 s. T6 did not recur (002's first question was judged and answered).

**Summary for SC-007.**
- **Agreement:** 6 of 6 (show) and 8 of 8 (auto).
- **Misreadings:** one (M1, show mode, nothing sent).
- **Fixed:** T1, T3 and T4.
- **Deferred:** T5, to the UX slice F1.
- **Open:** T6, not reproduced.
- **For the maintainer to weigh:** T2. Rules are per project; feature-specific answers need the feature named in the kind.
- **Prompts:** the save flow's prompts were clear in LazyVim once `Not now` came first.

## Independent Review 1

**Reviewer:** an independent agent with no access to the implementer's reasoning, judging only against the 007 documents and the constitution. Probes used the fake Herdr server and fake judge under `/tmp/sfr1-007-*` with their own HOME and XDG folders and an empty `HERDR_PANE_ID`; real Herdr only through `tests/herdr_live.sh`; no network; repository unchanged; temp folders removed.

**State reviewed:** `9729869`, clean tree. Runners, 2026-12-07 (all run by the reviewer):
- observer 29, reader 46, agents 18, workspaces 14: all passed;
- inbox 10 and waiting 12, in each of 3 runs; no flaky failures;
- `tests/offline.sh`: deny profile active, 29 + 46 + 18 + 14 + 10 + 12 passed;
- `tests/herdr_live.sh`: Q-live-005, 006 and 007 ok (Herdr 0.9.5).

The bodies of A2, W3 and W4 are unchanged since `298a892`; W1 changed only its heading text, as the amended contract asks.

**Requirements:**
- **Met:** FR-001 to FR-006, FR-008 to FR-011 and FR-014 to FR-018; SC-001 to SC-005 and SC-008. SC-007 is the maintainer's dogfooding (T070).
- **Partly not met:** FR-007, FR-012, FR-013 and SC-006 (S1); FR-012 without a completion marker (L1).
- **Checked and holding:** only a rule's reply, read again from `rules.find`, is ever sent automatically; each audit record is written before its send or rule change; the screen cannot close its untrusted-data block.

**Blockers:** none.

**Should-fix:**
- **S1. The judge can reply again in a turn the developer already answered, and a decision can be shown with no audit entry** (policy.lua `decide_item`, `auto_send`). Probe PR1: auto mode, rule P1, a judge answering after 2.5 s. The developer replied while the row said "judging…", the agent did not pick the reply up, and the delivery watch ended `not_confirmed`. The judge then sent P1's reply into the same turn, so the pane got two inputs. Probe PR1b: the same, but with the watch still running. The row showed "asked you — watching", and no `decision` or `refused` record was written. With the defaults (10 s watch, 15 s judge limit) the window is narrow. Suggested fix: once the developer has replied in an episode, the judge's outcome becomes "ask" and is recorded.
- **S2. The save flow cuts the reply prefill** (rules.lua `first_line`, used for both prefills): `agents.sanitize(s, 200)` cuts a sent reply to 200 characters and collapses its whitespace, although replies may have 500. A 325-character reply, accepted as prefilled, was saved as 202 characters ending in "…".

**Low / notes:**
- **L1.** Without `completion_seq`, an idle→done flip and a restart can give one turn a new marker, so a non-plan rule's reply is sent a second time (probe PR3c). The installed Herdr provides `completion_seq`, and `task_already_replied` covers the plan case.
- **L2.** A one-character question ("a") counts as found on the screen (probe PR4), so the check against an invented question is weak. Suggested: a minimum length.
- **L3.** The learning offer also follows `asked` decisions where a rule was named but a limit stopped it; FR-018 says "no rule applied". Harmless.
- **L4.** Possible causes of T6 (by reading): three early returns drop a judged result without a record (the item's key or session counter changed, the item is no longer listed or the mode changed, a restore that finds a send instead of a decision). Suggested: a debug line on each.
- **L5.** A rules file edited or removed by hand bypasses the audit trail and the risky-step confirmation; the spec allows hand editing.

**Fixes after Review 1** (2026-12-07, at the maintainer's go-ahead; L1 and L5 accepted):
- **S1.** A developer reply sent in a turn marks the item, and the audit history knows it by completion marker, so it survives a restart. `policy.decide` then asks with the new reason `developer_replied` and never replies. A send that finds the developer's reply still watched is recorded as `developer_replied` too.
- **S2.** The save flow prefills the kind up to 200 and the reply up to 500 characters, cut without a mark.
- **L2.** A judge's question needs at least 6 non-space characters to count as found.
- **L3.** No learning offer when a named rule was stopped by a check or limit. W6 no longer answers an offer after `consecutive_limit`.
- **L4.** With `vim.g.specforge.debug = true`, each place that drops a judgement writes a line to `stdpath('state')/specforge/debug.log`.
- **Tests:** new case R1 repeats probe PR1 (no second reply, decision recorded), checks the 500-character reply prefill and the minimum question length. Runs: waiting 13 (twice), inbox 10.

## Independent Review 2

**Reviewer:** an independent agent with no access to the implementer's reasoning, judging only against the 007 documents and the constitution. Probes used the fake Herdr server and fake judge under `/tmp/sfr2-007-*` with their own HOME and XDG folders and an empty `HERDR_PANE_ID`; real Herdr only through `tests/herdr_live.sh`; no network; repository unchanged; temp folders removed. Each probe was also run against `9729869` as a baseline.

**State reviewed:** `112e4d3` (the Review 1 fixes), clean tree. Runners, 2026-12-07 (all run by the reviewer):
- observer 29, reader 46, agents 18, workspaces 14: all passed;
- inbox 10 and waiting 13, in each of 3 runs; no flaky failures;
- `tests/offline.sh`: deny profile active, 29 + 46 + 18 + 14 + 10 + 13 passed;
- `tests/herdr_live.sh`: Q-live-005, 006 and 007 ok (Herdr 0.9.5).

**Review 1 findings:**
- **S1: confirmed fixed (run).** Q1 (PR1 again): one input, the decision `asked / developer_replied`, one record; at `9729869`, two inputs. Q2 (PR1b): the decision is recorded; at `9729869`, none. Q3 (a restart while judging): the old judgement dropped with a debug line, the turn judged again, `developer_replied` taken from the audit history, one input; a second restart restored the decision; at `9729869`, a second input.
- **S2: confirmed fixed (run, R1).**
- **L2: confirmed fixed (run)**, but see L-a.
- **L3: partly fixed (run)**; see L-b.
- **L4: confirmed fixed (run).** Q3 wrote the debug line.

**Regression checks (run, Q4):** a new turn of the same agent, also after a restart, is judged and replied to normally; a turn of another terminal with the same `completion_seq` is not affected; the learning offer still follows `no_rule` plus a developer reply.

**Blockers:** none. **Should-fix:** none.

**Low:**
- **L-a. The 6-character minimum refuses real short questions** (inbox.lua `judge_question_ok`): `Push?`, `Go on?`, `OK?`, `继续吗？`. Probe Q6: auto mode, S1 named for "Go on?". The decision was `question_not_found`, the item showed no question, and the developer's first reply was refused with `question_changed`. At `9729869`, S1 was sent. Safe (it asks), but a regression for short questions. Suggestion: about 3 characters, or accept a match with the adapter's own reading or a whole screen line.
- **L-b. L3 only partly fixed** (inbox.lua `RULE_NAMED`). The offer still follows `action_busy`, `rule_changed`, `mode_changed`, `audit_unwritable` and send refusals, where a named rule was also stopped (probe Q5). Harmless; unchanged since `9729869`.
- **Note (by reading):** `developer_replied` is set when the `authorized` record is written, before the send, so a failed developer send also makes the judge ask. Safe.

**Recommendation:** accept. L-a and L-b are Low, to fix or accept at the maintainer's choice.

**Fixes after Review 2** (2026-12-07, at the maintainer's choice; no third review):
- **L-a.** The minimum is now 3 non-space characters: "OK?", "Go on?" and "Push?" count, a single letter does not.
- **L-b.** The learning offer follows only `no_rule`, `rule_unknown`, `question_not_found`, `judge_error`, `judge_timeout` and `judge_invalid`, and never a named rule stopped by a check.
- **Runs:** observer 29, reader 46, agents 18, workspaces 14, inbox 10, waiting 13.

## Maintainer decision

**Accepted** by the maintainer on 2026-12-07, after dogfooding (T070), Review 1 and Review 2. The final tested state is the commit that records this decision. These limitations are approved:
- Review 1 L1: without Herdr's `completion_seq`, an idle→done flip and a restart can give one turn a new marker, so a non-plan rule's reply can be sent twice. Herdr 0.9.5 provides `completion_seq`.
- Review 1 L5: rules files edited or removed by hand bypass the audit trail and the risky-step confirmation; the spec allows hand editing.
- Review 2 note: a failed developer send also makes the judge ask ("you already replied in this turn"). Safe.
- Dogfooding T2: rules belong to a project, not a feature; a feature-specific answer needs the feature named in the rule's kind.
- Dogfooding T6: one show-mode turn had no decision record; not reproduced. The debug log (L4) can trace it if it recurs.
- Follow-up for the UX slice (F1): make the agent's question stand out in the inbox view (T5).

No third review. The branch is merged into `main`.

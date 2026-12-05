# Verification: Waiting Agents & Continue Policy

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

## Dogfooding (T046)

_To be done by the maintainer: the `claude` preset's markers and two-step delivery (R4), `completion_seq` across idle ↔ done (R2), the show-only agreement count, `ai` time-outs (R7), and the isolated auto check._

## Independent Review 1

## Independent Review 2

## Maintainer decision

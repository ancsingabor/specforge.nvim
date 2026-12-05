# Research: Waiting Agents & Continue Policy

Date: 2026-12-05. The Herdr findings were checked against **Herdr 0.9.5** (protocol 22): first in `herdr api schema --json` and the CLI help, then live on a headless `herdr server` under a temporary `HOME` (`/tmp/sfp-…`). A shell-script fake agent reported its state with `herdr pane report-agent`, printed a question and read one line. The maintainer's own Herdr session was never touched.

## R1 — How a reply reaches a waiting agent

- **Findings (live):**
  - `agent.prompt {target, text, wait?}` is Herdr's "submit a prompt to an agent". On an agent that reported itself `idle` through `pane report-agent` it returned `{"code":"agent_not_ready","message":"agent w1:p1 is not an active named agent"}` and sent nothing. It works only for agents that Herdr itself knows by name, which is not true for every agent kind.
  - A missing target gives `agent_not_found`.
  - `pane.send_input {pane_id, text?, keys?}` was verified in 006 R1: it types literal text and then key presses in one request, to any pane.
- **Decision:** deliver replies with `pane.send_input`, addressed by `pane_id`, one request per step that the waiting adapter returns (R4). This is the same path, action token and step checks (006 R6) as an inbox answer. `agent.prompt` stays unused.
- **Rationale:** it works for every agent kind. `agent.prompt` would add an agent-specific dependency on how Herdr launched the agent.
- **Alternatives considered:** `agent.prompt`: refused for self-reported agents. `pane.send_text` and then `pane.send_keys`: two requests where one does.

## R2 — Identifying a waiting episode

- **Findings (live):**
  - Each snapshot agent has `state_change_seq`, which goes up on every state change.
  - Each `idle` agent also has `completion_seq`, which is the `state_change_seq` at which the agent last finished. Over working → idle → working → idle → blocked → idle it read `2`, `4` and `6`, and it was `null` while the agent was working or blocked.
  - `done` cannot be reported by a hook (`--state` accepts only `idle`, `working`, `blocked` and `unknown`). Herdr derives it for agents it detects itself. It is not reproducible on the isolated server with a fake agent.
- **Decision:**
  - A **waiting episode** is identified by `(pane_id, terminal_id, kind, agent_session.value or none, completion marker)`. The completion marker is `completion_seq` when Herdr gives it. Otherwise it is the `state_change_seq` at which SpecForge first saw the agent idle or done after any other state.
  - An idle ↔ done flip with the same completion marker and the same question fingerprint is the same episode. A flip to `working`, `blocked`, `unknown` or ended ends it.
  - Just before a send, the fresh snapshot must show the same identity, a state of `idle` or `done`, and the same completion marker. A fresh screen read must give the same question fingerprint (006 R3).
- **Rationale:** `completion_seq` changes once per finished turn, which is exactly "the agent has worked since the item appeared" (FR-006). It does not change when only the presentation of a finished turn changes.
- **Expected limitation:** how Herdr sets `completion_seq` across an idle ↔ done flip is checked in dogfooding with a real agent, because `done` cannot be produced on the isolated server. The fake server covers both cases.

## R3 — Reading a waiting question

- **Decision:**
  - The waiting adapter reads `pane.read {source:"visible"}` (006 R2). An idle agent's last message is on the visible screen.
  - Herdr's status event and the final screen paint can arrive in either order. So the screen of a new idle or done episode is read at once, and once more 1 second later if the first read found no question. Then it is not read again until the episode ends. Waiting items need no 1-second timer: the screen of a waiting agent changes only when it works again, and that is a state change.
  - The context shown when an item is opened is the visible screen above the question, as in 006 (F7), and it is never stored.
- **Rationale:** at most two reads per finished turn. The 2-second limit for an item to appear (SC-001) holds.

## R4 — Waiting adapters (FR-002, clarification Q1)

- **Decision:** the 006 adapter contract gains two optional functions ([adapter contract](contracts/adapter.md)):
  - `read_waiting(screen) → {waiting, question}`
  - `deliver_reply(wparse, text) → steps`
  
  An adapter without them gets the generic behaviour. The same `vim.g.specforge.inbox.adapters` mapping chooses the adapter for blocked and waiting items alike.
  - **`generic`**: drops lines made only of box-drawing or rule characters, and lines that are only a prompt marker (`>`, `❯`, `›`, `$`, `%`, `#`). Among the last 6 remaining lines, it takes the last one that ends in `?` (after trailing quotes and brackets). The question is that line and up to 2 lines of the same paragraph above it. It delivers `{text = reply, keys = {'Enter'}}`.
  - **`line`**: uses the generic waiting behaviour.
  - **`claude`**: on by default for kind `claude`, and turned off with `claude = false`. It finds the input box at the bottom (a ruled or boxed block with a `>` prompt line). It takes the last assistant message above it, which starts at the last `⏺` marker. It is waiting when the last paragraph of that message contains a line ending in `?`; the question is that paragraph, at most 6 lines. It delivers `{text = reply}` and then `{keys = {'Enter'}}` as two steps, so Enter is not swallowed as part of a paste.
- **Rationale:** the generic adapter works for any agent with no knowledge of it. The `claude` preset knows where the input box is, so the status line under the box does not hide the question.
- **Expected limitations (FR-003):** a question that is not in the last paragraph; a question with no `?`; non-English text; a rhetorical or quoted question (false item); a screen that is redrawn after the read. The fixtures are synthetic copies of the screens. Dogfooding confirms the `claude` preset's markers and its two-step delivery.

## R5 — Watching while the dashboard is closed (clarification Q2)

- **Findings:** the dashboard owns the Herdr connection (`herdr.start` in `dashboard.open`, `herdr.stop` in its `BufWipeout`), and agent placement needs the project observations and Git worktree data it holds. `herdr.lua` has one connection.
- **Decision:**
  - A new small module, **`watch.lua`**, is a headless feeder. While the dashboard is closed, it holds the Herdr connection. It reads the registry, each project's features (`observer.read_project`) and worktrees (`workspaces.read_repo`), places agents with `agents.build`, and passes the views to `inbox.update`, just as the dashboard does. It re-reads observations when it starts and every 60 seconds.
  - **Handover:**
    - `dashboard.open` calls `watch.stop()` before its own `herdr.start`.
    - The dashboard's `BufWipeout` handler closes the inbox and audit views, keeps the inbox state, and calls `watch.start()`.
    - The inbox state (items, first-seen times, decisions) lives in `inbox.lua` and survives the handover.
  - **Start:** `plugin/specforge.lua` adds a `VimEnter` autocommand. After 2 seconds it requires `specforge.watch` and starts it, unless `vim.g.specforge.watch == false` or no project is registered. The watcher is silent when Herdr is unavailable, and keeps 004's reconnect timer.
  - `VimLeavePre` stops it.
- **Rationale:**
  - This meets Q2 without moving the dashboard's observation code. The existing suites read that code's state directly, so moving it would be a large refactor with no user value.
  - The duplication is limited to about 100 lines of orchestration that call the same functions.
- **Alternatives considered:**
  - Extracting a shared coordinator from `dashboard.lua`: cleaner, but a large refactor of a 1,750-line module whose suites inspect its internal state.
  - Running the dashboard hidden: it wipes its buffer when hidden, and its code is guarded on the buffer being open.
- **Cost:** one socket connection and the 004 subscription while Neovim runs. That means two screen reads per finished turn, and one observation pass a minute.

## R6 — Artifact facts (FR-010)

- **Decision:** a new function, `observer.feature_facts(checkout, feature_id)`, reads the facts fresh every time it is called. It reads them from the **workspace where the agent runs**: the 005 worktree whose branch maps to the feature, or the checkout when there is none.
  - **Phase:** it re-reads the three phase files and applies `observer.infer_phase` (Feature 001 FR-004). "Implementation phase" means the label `Task list present`.
  - **Next unchecked task:** the first line of tasks.md matching `^%s*[-*] %[ %]`. It returns the sanitized line text, cut to 200 characters, and its task ID (`T\d+`) when present.
  - It returns `{feature, phase, tasks_path, next_task = {id?, text} | nil}`, or an error.
- The facts are read when the decision is made, and again just before an automatic send (FR-012).

## R7 — Labellers (FR-009)

- **Decision:** a labeller is a Lua module with `name` and `label(input, cb)` ([labeller contract](contracts/labeller.md)). The input is `{question, next_task, kind}`. Its `cb(result)` result must be exactly `{label = 'continuation' | 'real_decision', reason = <string>}`. The core enforces the time limit, validates the result, and catches errors.
  - **`rules`** (the default, pure Lua, no I/O):
    - The label is **continuation** only when the question matches a continue pattern ("should I continue / proceed / go on / move on / start with / go ahead", "shall I …", "do you want me to continue / proceed", "ready to proceed", "next task", "next phase") and contains no decision marker.
    - Decision markers are: " or ", "which", "prefer", "option", a numbered or lettered list, more than one `?`, and destructive or out-of-plan words such as delete, remove, drop, reset, force, overwrite, push, deploy, release, migrate, production, credentials and secret.
    - Anything else is a **real decision**.
    - English only, and best-effort.
  - **`ai`**: calls `provider.run('label', prompt)` through Feature 002's boundary, with a new `label` schema: `{label: enum[continuation, real_decision], reason: string ≤ 200}`.
    - The prompt holds only the sanitized, masked question (at most 500 characters) and the next task's text (at most 200 characters), each in an untrusted-data block, using 002's `block` and `data_rule` helpers.
    - The provider command runs in its empty temporary directory, as in 002.
  - A developer's own module can be named instead. The tests use `tests/fixtures/fake_labeller.lua`.
- **Time limit:** `vim.g.specforge.policy.label_timeout_ms`, default 10,000. At the limit, the core cancels the request (`handle:cancel()` for `ai`), and the outcome is "ask the developer" with the reason "labeller timed out".
- **Expected limitation:** a cold `claude -p` start can take several seconds. If labels often time out in dogfooding, the maintainer raises the setting, or the finding is recorded. A time-out is always safe, because it asks the developer.
- **Rationale:** a rule-based default means no provider is contacted unless the developer chooses `ai`. A schema with an enum leaves no room for the model to compose text. The reason is shown and stored, and never sent.

## R8 — The rule and the limits (FR-011, clarification Q3)

- **Decision:** `policy.decide(item, facts, result, history)` is a pure function. Its outcome is `send` only if all of these hold, and otherwise `ask` with the first failing reason:
  1. The project's mode is `show` or `auto`, and the settings are valid.
  2. The label is `continuation`.
  3. The feature is known.
  4. The phase is `Task list present`.
  5. tasks.md has a next unchecked task.
  6. No automatic reply was sent to this agent while this was the next unchecked task.
  7. Fewer than `max_consecutive` (default 5) automatic replies were sent to this agent since its last developer reply.
- **History comes from the audit trail, not from memory.** The project's audit file is read for this agent's `authorized` records, where the agent is `terminal_id` plus session. So the limits still hold after Neovim restarts (constitution III). Rule 6 compares the task ID, or the task text when there is no ID.
- **One decision per episode:** the item holds its decision. On start, an episode that already has a `decision` record, or an `authorized` or `refused` record by the policy, in the audit trail is not decided again.
- The rule's name and version are stored with every decision (`continue-v1`).

## R9 — Configuration (FR-008, clarification Q5)

- **Decision:** `vim.g.specforge.policy`:
  - `projects`: a table keyed by registered project path (with `~` expanded and resolved). Each value is `{mode = 'off' | 'show' | 'auto', reply = string?, labeller = 'rules' | 'ai' | <module>?}`.
  - `label_timeout_ms` (default 10,000), `max_consecutive` (default 5) and `notify` (default `true`).
  - A worktree of a registered project uses that project's policy, as in 004 and 005 placement.
- **Validation:**
  - An unknown mode or labeller, a `reply` that is not a string or contains control characters or a newline, and a `reply` longer than 500 characters are all invalid.
  - With invalid settings the policy acts as off, and the developer is told once per session.
  - `auto` without a `reply` the developer set acts as off, with the notice "auto mode needs your own reply".
  - `show` without a `reply` uses the default `Yes, continue with the next task in tasks.md.`
- **Rationale:** `vim.g` is the developer's own configuration, as in 002–006. Nothing is read from the repository.
- **Limitation:** a project-local `.nvim.lua` (Neovim `exrc`) runs as the developer's configuration once the developer trusts it, so it could set `vim.g.specforge.policy`. Trusting that file is the developer's own decision. This is recorded in the quickstart.

## R10 — Audit records (FR-013 to FR-015)

- **Decision:** the same files and append path as 006 (R7), still `v = 1`. All new fields are optional, so 006 entries read unchanged.
  - Every new record has `item = "waiting"`. A record without `item` is a blocked item from 006.
  - **New `decision` record type:** the head of an entry for a show-only proposal (`outcome = "proposed"`) or a decision that asks the developer (`outcome = "asked"`). It carries the common item fields and a `policy` table: `{mode, rule, outcome, reason_code, label, reason, labeller, facts}`.
  - **Automatic send:** the `authorized` record has `authorized_by = "policy"`, `via = "policy"` and the `policy` table. `sent`, `send_failed`, `confirmed` and `not_confirmed` follow it, as in 006. A failed fresh check writes `refused`, with the same fields.
  - **Accepting a show-only proposal:** the `authorized` record has `authorized_by = "developer"`, `via = "inbox"` and `proposal = <decision entry id>`.
  - The waiting episode's identity is stored in `agent`, with the added `completion` field.
  - **Filter:** the audit view adds `A`, a toggle for "automatic replies only" (`authorized_by == "policy"`). It combines with the project and feature filters. `a` keeps its 006 meaning (show all).
- **Rationale:** these are additive fields and one new head type. The 006 reader shows a `decision` entry as its outcome text. The trail stays append-only.

## R11 — The inbox and dashboard

- **Decision:**
  - **Markers in the dashboard's `Inbox (N)` section and in the inbox view:** `!` for blocked and `?` for waiting, with the words "waiting for a reply" in the opened item. Show-only items add `→ would send` or `→ would ask`. The colour pass stays out of scope (F1).
  - **Keys on a waiting item:**
    - `t`: reply, then a one-line input.
    - `y`: accept the policy's proposal, which fills in the fixed reply.
    - `s`, `f`, `L` and `q`: as in 006.
    - Both `t` and `y` end in 006's confirmation, `Send to <agent> (<feature>): <reply>?`.
  - **Notices:**
    - **Automatic reply:** the inbox view shows "policy replied to <agent>" for 10 minutes. With `notify = true`, a `vim.notify` names the agent, the feature and the reply.
    - **Auto-mode escalation:** a `vim.notify` names the agent and the reason.
    - No notification in off or show mode (out of scope).
- **Keystrokes (SC-002):**
  - A reply is `t`, the text, `<CR>`, then Send: 3 keys plus the text.
  - Accepting a proposal is `y`, then Send: 2 keys.

## R12 — Testing

- **Decision:**
  - **Fake Herdr server** (`tests/support.lua`): it gains `completion_seq` in scripted snapshots and idle or done states with scripted screens. Everything else is as in 006.
  - **`tests/waiting.lua`** (new, headless and offline, in `tests/offline.sh`): W1–W9 and A2 ([quickstart](quickstart.md)).
  - **Labellers:** `tests/fixtures/fake_labeller.lua` returns scripted labels, errors and delays. The `ai` labeller is checked once with 002's `tests/fixtures/fake_provider.sh`. No real provider is used.
  - **Q-live-007** in `tests/herdr_live.lua`: on the isolated server, a fake agent reports `idle` with a question. The check verifies `completion_seq`, the reply through `pane.send_input`, the rise in `state_change_seq`, and that `agent.prompt` gives `agent_not_ready`.
- **Rationale:** lean testing (maintainer preference, constitution VI). One suite, one live check, dogfooding, and at most two reviews.

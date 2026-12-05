# Research: Human Inbox

Date: 2026-12-03. Every Herdr finding below was checked against **Herdr 0.9.5** (API protocol 22). It was first checked in `herdr api schema --json`, then live on a headless `herdr server` under a temporary `HOME`. A scripted fake agent reported `blocked` with `herdr pane report-agent`, printed a numbered question and read one line. The maintainer's own Herdr session was never touched.

## R1 — How an answer reaches a blocked agent

- **Findings (live):**
  - `agent.prompt` refuses a blocked agent: `{"code":"agent_blocked","message":"agent w1:p1 is blocked and requires interactive input"}`. Nothing is sent. Its help says the same.
  - `pane.send_input {pane_id, text?, keys?}` sends literal text and then key presses in **one request**. `{text:"1", keys:["Enter"]}` reached the fake agent, which went from `blocked` to `idle`.
  - `pane.send_keys {pane_id, keys}` refuses an unknown key name with `invalid_key`, and sends nothing.
  - A missing pane gives `pane_not_found`.
  - `pane.send_text` accepts a text containing `\n`. A newline would reach the agent as Enter, so the core never sends one (R6).
  - `agent.send_keys {target, keys}` does the same as `pane.send_keys`, addressed by agent target.
- **Decision:** send an answer with `pane.send_input`, addressed by `pane_id`, in a single request for each step the adapter returns (R4). Use no `agent.*` method for sending.
- **Rationale:**
  - It is the only published way to answer a blocked agent.
  - One request per step means no other input can come between the text and its Enter.
- **Alternatives considered:**
  - `agent.prompt` refuses blocked agents.
  - `pane.send_text` followed by `pane.send_keys` takes two requests where one does.

## R2 — Reading the question

- **Findings (live):**
  - `pane.read {pane_id, source, lines?, format:"text", strip_ansi:true}` returns `result.read.{text, truncated, revision, source}`.
  - Sources:
    - `visible`: the current screen.
    - `recent`: the scrollback, with lines wrapped as on screen.
    - `recent_unwrapped`: the scrollback, without the wrapping.
    - `detection`: the text Herdr's own detection looked at.
  - `revision` stayed 0 while the screen changed, so it cannot tell whether the screen changed.
  - The `--message` given to `pane report-agent --state blocked` did **not** show up as `state_labels`. Herdr's status text is therefore often missing, and must not be relied on.
- **Decision:**
  - The adapter reads the question from `pane.read {source:"visible"}`.
  - The context shown in the inbox (FR-003) is `pane.read {source:"recent", lines:40}`. Changed in dogfooding (F7): with Claude Code, `recent` returned older scrollback rather than the lines above the question, so the context is now the 15 lines above the question on the `visible` screen, or its last 15 lines when the question is not understood.
  - Both are sanitized. Neither is stored.
  - The generic behaviour shows `state_labels.blocked` when Herdr gives one, and otherwise "question could not be read".
- **Rationale:** a blocked agent's prompt is on the visible screen. The scrollback is only context.
- **Alternatives considered:**
  - `detection`: its contents are Herdr's own concern and may change.
  - Subscribing to `pane.output_matched`: Herdr would have to know the patterns, and that is the adapter's job.

## R3 — "Still the same agent, still the same question" (FR-005)

- **Findings (live):**
  - Snapshot panes and agents carry `terminal_id`, which is fixed for the life of the pane's terminal.
  - They carry `agent`, the kind, for example `claude` or a custom label.
  - Agents carry `state_change_seq`, which went up by one on every state change (2 = blocked, 3 = idle after the answer).
  - `agent_session` is set when the agent reports a session ID. It was null for the fake agent.
  - Herdr reports no time at which blocking began.
- **Decision:**
  - A **blocked episode** is identified by `(pane_id, terminal_id, agent kind, agent_session.value or none, state_change_seq)`. Just before sending, SpecForge takes a fresh snapshot, and any field that differs refuses the send ("agent replaced", "no longer waiting", "ended").
  - It then reads the screen again and asks the adapter to parse it. The **question fingerprint** is computed from the parsed question and choice labels, with whitespace collapsed. If it differs, the send is refused ("the question changed"). Spinners, timers and the cursor are not in the parse, so they do not change the fingerprint.
  - Waiting time counts from when SpecForge first saw the episode, which is kept in memory only (spec assumption).
- **Rationale:** `state_change_seq` catches every unblock-and-reblock, even a quick one. The fingerprint catches a follow-up question that keeps the agent blocked.
- **Expected limitation:** a change can still happen in the few milliseconds between the last check and `pane.send_input`. It is recorded here and not engineered around (lean slice).

## R4 — The adapter contract and the presets (FR-007, clarification Q1)

- **Decision:**
  - An adapter is a Lua table with `read(screen) → parse` and `deliver(parse, answer) → steps` ([contract](contracts/adapter.md)). The core picks it from the pane's `agent` kind, using `vim.g.specforge.inbox.adapters`. A value is a preset name, a Lua module name (the developer's own adapter) or `false` (off).
  - Presets ship in `lua/specforge/adapters/`:
    - **`generic`**: always used when nothing else applies. It shows the status text and sends nothing.
    - **`line`**: vendor-neutral and opt-in. For an agent that prints a question and reads one line, it offers free text, and `y`/`n` choices when the prompt shows `[y/n]` or `(y/N)`. The developer maps a kind to it.
    - **`claude`**: on by default for kind `claude`, and can be turned off with `claude = false`. It reads numbered choice menus (permission prompts and multiple-choice questions) and delivers a choice by its number key. It offers free text only when the menu has a "type something" option. It then delivers that option's number, the text, and Enter.
  - The core validates the steps an adapter returns (R6). Nothing in the core names a vendor except the default mapping table.
- **Rationale:**
  - The maintainer chose presets in the core, swappable (Q1 B), and the constitution allows a default preset.
  - `line` gives a vendor-free way to answer, so the core's send path is tested without any vendor.
- **Expected limitations (FR-012), at specification level:**
  - Claude Code's exact keys for its menus (does a number key submit at once, or does it need Enter?) are confirmed on the maintainer's machine during dogfooding. The `claude` preset's fixtures are synthetic copies of those screens.
  - If a menu cannot be driven safely, the preset reports `understood = false`, and the item falls back to "open the pane".
- **Alternatives considered:**
  - Adapters only outside the core (Q1 A).
  - A separate repository (Q1 C).
  - Matching by window title rather than by kind (not stable).

## R5 — Live updates

- **Finding:** Feature 004 already subscribes to `pane.agent_status_changed` for every pane, and re-reads the snapshot 100 ms after any event.
- **Decision:**
  - Inbox items are derived from the same agent views, filtered to state `blocked`.
  - A new episode triggers one `pane.read` (`visible`) for its adapter's parse. While any agent is blocked and the dashboard is open, a 1-second timer reads each blocked agent's screen again. Herdr sends no event for a screen change, so the timer is what makes sure that a follow-up question with no state change still refreshes the item and clears a skip (FR-008). It is also read when the developer opens the item, and just before a send.
  - No new subscription is needed.
- **Rationale:** this meets FR-002's 2 s with the existing mechanism (004 SC-002).

## R6 — Safety of what is sent

- **Decision:** the core sends only what passes these checks:
  - **Text:** no control characters (`%c`, which includes `\n` and ESC), at most 2,000 characters. A multi-line free-text answer is refused before sending with "this agent takes one line" (spec edge case).
  - **Keys:** names from an allow-list: `Enter`, `Esc`, `Tab`, `Up`, `Down`, `Left`, `Right`, `Space`, `Backspace`, single digits and single letters.
  - **Steps:** at most 4 per answer.
  - A `pane.send_input` error (`invalid_key`, `pane_not_found`, a transport error) stops the remaining steps. The outcome is recorded as `send_failed`, with the steps already sent.
  - There is never an automatic retry (constitution III).
- **Rationale:** an adapter, even a buggy or third-party one, cannot make SpecForge type a shell command line or an escape sequence.

## R7 — The audit trail (FR-009–FR-011, clarifications Q2 and Q4)

- **Decision:**
  - **File:** `stdpath('state')/specforge/audit/<project key>.jsonl`, where the project key is Feature 001's registry key, the SHA-256 of the project path. Agents outside every registered project go to `unregistered.jsonl`. The folder is created with mode 0700 and the files with 0600.
  - **Records:** append-only. Each record is one JSON line written with `O_APPEND` and then fsync'd. An **entry** is all records that share an `id` ([data model](data-model.md#audit-entry)).
  - **Order of a send:**
    1. Fresh checks (R3).
    2. If they fail, a `refused` record.
    3. Otherwise an `authorized` record. If this write fails, nothing is sent.
    4. `pane.send_input`.
    5. A `sent` or `send_failed` record.
    6. After the watch (R8), a `confirmed` or `not_confirmed` record.
  - An `authorized` record with no later record means the outcome is unknown (Neovim stopped mid-send). The audit view shows that, and SpecForge never resends.
  - **Stored agent text:** the parsed question and choice labels only, sanitized (escape sequences and control characters removed), secrets masked (R9), and cut to 500 characters together, with `shortened: true`.
  - **Stored answer:** the developer's answer, with secrets masked the same way.
  - **Retention:** SpecForge never deletes, truncates or rewrites these files. Deleting them is the developer's choice.
- **Rationale:**
  - Writing the authorization before the send satisfies "an answer that cannot be recorded is not sent".
  - Outcome records keep the trail append-only and leave a later policy slice clean records to read.
- **Alternatives considered:**
  - One record rewritten in place: breaks append-only.
  - A record written only after the send: an answer could then be sent and never recorded.

## R8 — Was the answer taken? (FR-006, clarification Q2)

- **Decision:**
  - After a `sent`, SpecForge watches the snapshots it already receives.
  - If the episode's `state_change_seq` changes, or the pane leaves `blocked`, within `vim.g.specforge.inbox.confirm_ms` (default 10,000 ms), the outcome is `confirmed`.
  - Otherwise it is `not_confirmed`, and the item says "the answer may not have been taken" and offers "open the pane".
  - If the dashboard closes before the time is up, nothing is written, and the entry stays "sent, not confirmed".
- **Rationale:** it uses the live updates already in place and needs no extra Herdr call.

## R9 — Masking secrets (FR-010)

- **Decision:** best-effort patterns, each replaced by `[masked]`:
  - Well-known token prefixes: `sk-`, `ghp_`, `gho_`, `ghs_`, `github_pat_`, `glpat-`, `xox[abpr]-`, `AKIA`, `AIza`.
  - JWT-like `eyJ….eyJ…` strings.
  - PEM `-----BEGIN … KEY-----` blocks.
  - `key=value` and `key: value`, where the key contains `password`, `passwd`, `secret`, `token`, `api_key`/`apikey`/`api-key` or `authorization`, or is the word `pass` (`pass`, `db_pass`, not `passed`).
  - `Bearer` and `Basic` credentials of at least 8 characters that contain a digit, `=+/` or mixed case (added after Review 1, L3).
  - Passwords in URLs: `scheme://user:[masked]@host` (added after Review 1, L3).
  - Any run of 32 or more characters from `[A-Za-z0-9+/_=-]` that mixes letters and digits.
- **Expected limitation:** secrets with no recognizable shape (a short password in plain words) are not detected. The inbox stores only the question and the answer, which keeps the exposure small. The spec states this: FR-010 marks masking as best-effort.

## R10 — Where the inbox appears (clarification Q3)

- **Decision:**
  - **Dashboard:** an `Inbox (N)` section at the top, one line per item (`agent · feature · 3m · start of question`). `<CR>` on such a line, or `i` anywhere, opens the inbox view.
  - **Inbox view:** a separate buffer, `specforge://inbox`, opened in a split below the dashboard, so the dashboard and its Herdr connection stay alive. The dashboard buffer is wiped when hidden. The view shows the item list. The open item shows its question, numbered choices and context.
  - **Keys in the inbox view:**
    - `1`–`9`: pick a choice.
    - `t`: free text.
    - `s`: skip.
    - `f`: open the pane.
    - `L`: open the audit trail.
    - `q`: close.
  - **Confirmation:** one prompt, short, with the key information at the end, following the LazyVim lesson from 005: `Send to <agent>: <answer>?`. As built, it is a `vim.ui.select` of Send and Cancel, so with LazyVim's picker Enter takes Send; with stock Neovim it takes `1<CR>` (Review 1 N1). The prompt names the feature (dogfooding F4).
  - **Audit trail:** `L` on a dashboard project or feature row opens it filtered to that project or feature.
- **Keystrokes (SC-002):**
  - A choice is `<number>`, then Send: 2 keys with a picker where Enter takes the first item.
  - Free text is `t`, the text, `<CR>`, then Send: 3 keys plus the text with such a picker.

## R11 — Testing

- **Decision:**
  - **Fake Herdr server** (`tests/support.lua`): extended with a `pane.read` handler that serves scripted screens, and a `pane.send_input` handler that records every call per pane and can be scripted to fail.
  - **`tests/inbox.lua`:** tests I1–I9 (see [quickstart](quickstart.md)). It runs headless and offline, and is added to `tests/offline.sh`.
  - **Adapter checks:** synthetic screen fixtures, inline in `tests/inbox.lua`. No real agent output is committed.
  - **`tests/herdr_live.lua`:** Q-live-006 runs the R1–R3 checks against the installed Herdr, using the fake agent script from this research.
- **Rationale:** lean testing, following the maintainer's preference and constitution VI. Every FR and SC maps to one test or to dogfooding.

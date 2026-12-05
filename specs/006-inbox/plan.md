# Implementation Plan: Human Inbox

**Feature** 006-inbox · **Date** 2026-12-03 · [Specification](spec.md)

## Summary

Every agent Herdr reports as blocked becomes an inbox item. The dashboard shows it on one line at the top, and the inbox view shows its question, choices and context. The developer answers by number or with free text, confirms once, and SpecForge sends the answer to that one pane. Every answer is recorded.

- **Sending:** `pane.send_input`, behind 005's action token. `agent.prompt` refuses blocked agents (R1).
- **Same agent, same question:** just before sending, a fresh snapshot must show the same episode (`pane_id`, `terminal_id`, kind, session and `state_change_seq`). A fresh read of the screen must give the same question fingerprint (R3).
- **Agent-agnostic:** pure-Lua adapters, chosen by Herdr's agent kind. The presets are `generic` (never sends), `line` (vendor-neutral, opt-in) and `claude` (on by default, can be turned off). The core checks every step an adapter returns (R4, R6).
- **Audit:** an append-only JSONL file per project in the user's state folder. The `authorized` record is written before the send, and outcome records follow it. Agent text stored is limited to the question and choices, at most 500 characters, sanitized and masked (R7, R9).
- **Verification:** every new Herdr capability was checked live on 0.9.5 on an isolated server ([research](research.md)).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2 on macOS. Bundled APIs only (`vim.uv`, `vim.json`, `vim.fn.sha256`, `vim.ui.select`, `vim.ui.input`). No new dependency. |
| Herdr | TUI 0.9.5, protocol 22, minimum 0.9.5 (unchanged). `pane.read` is added as a read method and `pane.send_input` as an action method. See the [Herdr contract](contracts/herdr.md). |
| Spec Kit | Not touched |
| Storage | New: `stdpath('state')/specforge/audit/<project key>.jsonl` and `unregistered.jsonl` (R7). Everything else is in memory. See the [data model](data-model.md). |
| Configuration | `vim.g.specforge.inbox = { adapters, confirm_ms, context_lines }`, all optional |
| Validation | `tests/inbox.lua` (I1–I9, A1) on the 004 fake server, extended with `pane.read` and `pane.send_input`. Q-live-006 in `tests/herdr_live.lua`. Then dogfooding. See the [validation guide](quickstart.md). |
| Performance | Items appear within 2 s, through 004's events. Each new episode costs one `pane.read`, and each send two reads plus one write per step. |
| Scale | Up to about 20 agents across a few projects. Audit files grow by roughly 1 KB per answer. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. No Spec Kit artifact is read or written. | The question shown is labelled "reported by the agent", with the adapter's name. Nothing derived from a spec is involved. |
| II — local-first | Pass. Herdr and files are local. | No network. The audit trail is in the user's local state folder. The offline suite runs I1–I9. |
| III — deterministic coordination | Pass. Agent state comes only from Herdr. | Fresh checks happen before every send. There is no automatic retry. An `authorized` record without an outcome shows as "outcome unknown" and is never resent. Delivery is judged by `state_change_seq`, not by agent prose. |
| IV — bounded autonomy | Pass. Every answer is explicit and confirmed. Classifier and policy are out of scope. | `pane.send_input` needs the action token, and only the confirmed send action takes it. The audit record names the action (answer), the session (episode), the decision (the answer) and the authorizing person (`authorized_by = "developer"`). |
| V — isolation and security | Pass. Agent output is untrusted. | Sanitizing and secret masking (R9). Context is never stored. Steps are validated, so there is no newline, no escape and no unknown key (R6). Files have mode 0600. Tests use an isolated `HOME`, synthetic screens and no real agent output. |
| VI — evidence-based completion | Pass. Recognition is marked best-effort in the spec (FR-012), with its limitations stated in advance. | I1–I9, A1, Q-live-006 and dogfooding map every FR and SC. There are two reviews at most. |
| VII — replaceable integrations | Pass. Herdr's published socket API only. | The contract is extended, and both methods were verified live on 0.9.5. Adapters are pluggable modules. The only vendor name in the core is a default mapping entry that can be turned off. |
| VIII — incremental delivery | Pass. One slice, dogfooded on SpecForge's own agents. | Two new modules, three presets, and changes to `herdr.lua`, `agents.lua` and `dashboard.lua`. No daemon. |

There are no violations, so Complexity Tracking is omitted.

**New abstraction, justified (VII):** the adapter contract. It is required by the spec's FR-007, and it is the smallest shape that keeps vendor knowledge out of the core.

**Spec changes from research:** FR-010 now marks secret masking as best-effort, with its limitation (R9, constitution VI). R1 (`agent.prompt` refuses blocked agents) and R2 (status text is often missing) are handled by the design, and need no spec change.

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Herdr contract](contracts/herdr.md) · [Adapter contract](contracts/adapter.md) · [Dashboard and inbox view](contracts/dashboard.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/inbox.lua`** (new):
  - Turning agent views into episodes and items (data model).
  - First-seen times, skips and ordering.
  - Adapter selection and safe calls.
  - The fingerprint, the fresh checks, the send action and its steps.
  - The delivery watch (R8).
  - The 1-second re-read timer for blocked items, which runs only while the dashboard is open and items exist (R5).
  - The inbox view buffer and its keys, opened in a split below the dashboard, never in its window ([dashboard contract](contracts/dashboard.md#where-the-views-open)).
- **`lua/specforge/audit.lua`** (new):
  - The file per project.
  - Append with fsync, modes 0700 and 0600.
  - Sanitizing, masking (R9) and the 500-character cut.
  - Reading and merging records into entries, with filters.
  - The audit view buffer, opened in a split below the dashboard, as for the inbox view.
- **`lua/specforge/adapters/generic.lua`, `line.lua`, `claude.lua`** (new): the presets ([adapter contract](contracts/adapter.md)).
- **`lua/specforge/herdr.lua`:**
  - Add `pane.read` to `ALLOWED` and `pane.send_input` to `ACTIONS` (result `ok`).
  - Validate `pane_read` results.
  - Extend snapshot validation with `terminal_id`, `agent_session` and `state_change_seq`.
- **`lua/specforge/agents.lua`:** carry `terminal_id`, `kind`, `session` and `seq` on agent views.
- **`lua/specforge/dashboard.lua`:**
  - The `Inbox (N)` section, and `<CR>` on its lines.
  - The keys `i` and `L`.
  - Passing snapshot changes to `inbox.lua`.
  - Closing the inbox and audit views, and stopping the re-read timer, in its `BufWipeout` handler.
- **`tests/support.lua`:** fake server handlers for `pane.read` (scripted screens per pane) and `pane.send_input` (a log per pane, scriptable errors).
- **`tests/inbox.lua`** (new): I1–I9 and A1.
- **`tests/fixtures/fake_agent.sh`** (new): the line-reading fake agent for Q-live-006.
- **`tests/herdr_live.lua`:** Q-live-006.
- **`tests/offline.sh`:** also runs `tests/inbox.lua`.
- **`VISION.md`:**
  - Slice 006 becomes "Human Inbox" (inbox, answering, audit trail).
  - The classifier and policy become the next slice, and later slices shift.
  - This follows the spec's scope-split assumption.

**Order:**
1. The `herdr.lua` additions, with the fake server handlers.
2. `audit.lua`, including masking and the cut (I8 storage parts).
3. Adapters and the core's step validation (A1, I6).
4. `inbox.lua` items and live list (I1, I7), then the send path with checks and watch (I3, I4, I5).
5. The dashboard section, the inbox and audit views, and keys (I2, the I8 view parts, I9).
6. Q-live-006, the offline suite and VISION.md.
7. Dogfooding (SC-007), including confirming the `claude` preset's keys (R4).

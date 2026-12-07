# Implementation Plan: Waiting Agents & Reply Rules

**Feature** 007-waiting-agents · **Date** 2026-12-05, amended after dogfooding the same day · [Specification](spec.md)

> **Amendment.** The first version below (continue policy, labellers) is implemented and dogfooded (commits `28db052`…`298a892`). The section [Amendment after dogfooding](#amendment-after-dogfooding) at the end is the plan for the amended spec: it replaces the labeller and the continue policy with a judge and reply rules, and relaxes the check before sending. Where they conflict, the amendment wins.

## Summary

An agent that Herdr reports as idle or done, and whose last message asks something, becomes a **waiting item** in the 006 inbox, marked `?`. The developer replies with `t` and one confirmation. SpecForge re-checks the agent and the episode, writes the audit record, sends with `pane.send_input`, and watches for pickup, exactly as for 006 answers.

An optional per-project **continue policy** (off, show, auto) labels each waiting question with a swappable labeller (`rules` or `ai`). It reads the facts from the feature's tasks.md and applies a fixed rule. The only text it can ever send is the developer's fixed reply.

- **Detection:** waiting adapters extend the 006 adapter contract. The `generic` adapter works for any agent ("last line ending in `?`"), and the `claude` preset reads Claude Code's input box (R4).
- **Episode:** identified by Herdr's `completion_seq`, verified live, so "has worked since" is exact (R2).
- **Sending:** `pane.send_input`, not `agent.prompt`, which refuses self-reported agents (verified live, R1).
- **Background (Q2):** a small `watch.lua` feeds the inbox while the dashboard is closed, and hands over to the dashboard when it opens (R5).
- **Policy:** a pure rule over the label, the artifact facts, and the history read from the audit trail. That history gives one automatic reply per task and at most 5 in a row, and it still holds after a restart (R8).
- **Audit:** additive fields and one new `decision` record in the same append-only files. The `A` filter shows only automatic replies (R10).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2 on macOS. Bundled APIs only. No new dependency. |
| Herdr | 0.9.5, protocol 22, minimum unchanged. No new method. `agents[].completion_seq` is now read. See the [Herdr contract](contracts/herdr.md). |
| Spec Kit | Read only: the phase files and tasks.md of the agent's feature, in its workspace (R6) |
| Model provider | Only through Feature 002's `provider.run`, with a new `label` schema, and only when a project chooses the `ai` labeller (R7) |
| Storage | The 006 audit files, with additive fields (R10). Everything else is in memory. |
| Configuration | `vim.g.specforge.policy` (projects, `label_timeout_ms`, `max_consecutive`, `notify`) and `vim.g.specforge.watch`. See the [data model](data-model.md#continue-policy-settings). |
| Validation | `tests/waiting.lua` (W1–W9, A2) on the fake server with a fake labeller. Q-live-007. Dogfooding. See the [validation guide](quickstart.md). |
| Performance | Items appear and disappear within 2 s. Up to two screen reads per finished turn. A `rules` decision is immediate; `ai` is bounded by `label_timeout_ms` (10 s). |
| Scale | About 20 agents across a few projects. The audit history is read per decision from one project file, which is small. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. Spec Kit artifacts are only read. | tasks.md and the phase files are read, never written. The labeller's reason is labelled as derived and is never presented as artifact text. The question is labelled "reported by the agent". |
| II — local-first | Pass | Herdr, files and the watcher are local. The provider is contacted only with the `ai` labeller, through 002's boundary. The offline suite runs W1–W9. |
| III — deterministic coordination | Pass. Agent state comes only from Herdr. Artifact facts come only from files. | Episodes come from `completion_seq` (R2). Fresh checks come before every send. There is no retry. The limits and the one-decision-per-episode rule are rebuilt from the audit trail after a restart (R8). Pickup is judged from Herdr state, never from agent prose. |
| IV — bounded autonomy | Pass. The labeller only proposes, and explicit policy decides. | The pure rule `decide()` makes the decision. Unknown labels, errors, time-outs and missing facts ask the developer. The only automatic text is the developer's reply, unchanged. Auto mode is opt-in per project, with its own reply. The action token is enforced at the point of sending. The audit records the action, the session (episode), the decision, the label, the facts, and the rule and mode or the person. |
| V — isolation and security | Pass. Agent messages are untrusted. | The question reaches the labeller only as masked data in untrusted blocks. Labeller output is an enum, so it cannot change the reply. The settings come only from `vim.g`, never from the repository. The 006 step checks and masking apply. Tests use an isolated `HOME`, the fake server and the fake labeller. |
| VI — evidence-based completion | Pass. Detection and labelling are marked best-effort, with their limitations stated (FR-003, FR-009). | W1–W9, A2, Q-live-007 and dogfooding map every FR and SC. Two reviews at most. |
| VII — replaceable integrations | Pass | No new Herdr method. Adapters and labellers are pluggable modules. Vendor names appear only in the `claude` preset and in 002's provider preset. |
| VIII — incremental delivery | Pass | Four new modules (`watch`, `policy`, two labellers) and extensions to existing ones. Dogfooded on SpecForge. |

There are no violations, so Complexity Tracking is omitted.

**New abstractions, justified (VII):**
- **The labeller contract:** FR-009 requires a swappable labeller.
- **`watch.lua`:** clarification Q2 requires watching with the dashboard closed. A small feeder is the smallest design that does not refactor the dashboard (R5).

**Spec notes from research:** no spec change is needed. Two expected limitations are recorded for dogfooding:
- `completion_seq` across idle ↔ done (R2);
- `ai` labeller latency against the 10 s default (R7).

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Adapter contract](contracts/adapter.md) · [Labeller contract](contracts/labeller.md) · [Herdr contract](contracts/herdr.md) · [Dashboard and views](contracts/dashboard.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/inbox.lua`:**
  - Waiting items: `type`, the waiting episode key, up to two screen reads, and the `read_waiting` call with fallbacks.
  - The reply action (`t`) and the accept action (`y`) through the 006 confirmation, fresh checks (R2), audit-first send, and watch. The pickup rule: working, blocked, or a new `completion_seq`.
  - Calls `policy.on_item()` for new waiting items.
  - The inbox view's waiting layout, policy lines and notices.
  - `M.close_views()` keeps the state when the dashboard closes. `M.stop()` stops everything.
- **`lua/specforge/policy.lua`** (new):
  - Settings and their validation (R9).
  - Labeller loading and calls with the time limit (R7).
  - `decide()`, the pure rule (R8).
  - History from the audit trail.
  - The decision flow for show and auto, the automatic send through `inbox`'s send path with `policy.reply`, and notifications.
- **`lua/specforge/labellers/rules.lua`, `ai.lua`** (new): the [labeller contract](contracts/labeller.md).
- **`lua/specforge/watch.lua`** (new):
  - The headless feeder: registry, observations every 60 s, worktrees, `herdr.start`, `agents.build`, `inbox.update`.
  - `start()` and `stop()`, and the `VimLeavePre` stop (R5).
- **`lua/specforge/adapters/generic.lua`, `line.lua`, `claude.lua`:** `read_waiting` and `deliver_reply` ([adapter contract](contracts/adapter.md)).
- **`lua/specforge/audit.lua`:**
  - The `decision` type.
  - The `item`, `policy` and `proposal` fields, and outcome texts.
  - `history(project, agent)` for R8.
  - The `A` filter.
- **`lua/specforge/provider.lua`:**
  - The `label` schema and `label_prompt()`.
  - Expose `block` and `data_rule` for it.
- **`lua/specforge/observer.lua`:** `feature_facts(checkout, feature_id)` (R6).
- **`lua/specforge/herdr.lua`:** validate the optional `completion_seq`.
- **`lua/specforge/agents.lua`:** carry `completion` on agent views.
- **`lua/specforge/dashboard.lua`:**
  - `?` lines and policy suffixes in `Inbox (N)`, plus the "Policy replied" lines.
  - Handover: `watch.stop()` in `open`, then `inbox.close_views()` and `watch.start()` in `BufWipeout`.
- **`plugin/specforge.lua`:** a `VimEnter` autocommand that starts the watcher after 2 s, unless `watch = false` or no project is registered.
- **`tests/support.lua`:** `completion_seq` and idle or done screens in the fake server.
- **`tests/waiting.lua`** (new): W1–W9 and A2.
- **`tests/fixtures/fake_labeller.lua`, `fake_waiting_agent.sh`** (new).
- **`tests/herdr_live.lua`:** Q-live-007.
- **`tests/offline.sh`:** adds `tests/waiting.lua`.
- **`VISION.md`:**
  - Slice 007 becomes "Waiting Agents & Continue Policy".
  - The permission-prompt risk classifier is noted as deferred.
  - Capability 6 now mentions that the continue policy may send the developer's fixed reply.
  - This follows the spec's scope assumption.

**Order:**
1. `herdr.lua` and `agents.lua` fields, and the fake server additions.
2. The waiting adapters, with A2.
3. Waiting items, the reply path and the watch in `inbox.lua` (W1, W3, W4).
4. Audit extensions (the W9 storage parts).
5. `observer.feature_facts`, the labellers, `policy.lua`, show mode, then auto mode (W5–W8).
6. The dashboard and view changes, and the `A` filter (W9 view parts).
7. `watch.lua`, the handover and the plugin start (W2).
8. Q-live-007, the offline suite and VISION.md.
9. Dogfooding (SC-007).

---

## Amendment after dogfooding

### Summary

Where the judge is on for a project (`show` or `auto`), an **AI judge** reads each finished turn once and returns whether the agent asks something, the question (which must be on the screen), the reply rule that applies or none, a reason, and a suggested kind. A pure `decide()` turns that into **reply** (only an enabled rule's reply, within the limits, with "continues the plan" rules needing a next task) or **ask**. The developer's **reply rules** live in a shared list and per-project lists under Neovim's state folder; after the developer answers a question the judge left to them, SpecForge offers to save it as a rule. The check before sending compares the completion marker and looks for the question anywhere on the screen, so UI text added below a message no longer refuses a send. Where the judge is off, the first version's reading stands, and no provider is contacted. [Research](research.md) R13–R20.

### Technical Context (changes)

| Topic | Design |
| --- | --- |
| Model provider | Only through 002's `provider.run`, new `judge` schema; one call per finished turn in projects with the judge on, bounded by `timeout_ms` (15 s) (R15) |
| Storage | The 006 audit files (new `judge` field, `rule` records, `audit/shared-rules.jsonl`) and the rules files `stdpath('state')/specforge/rules/*.json`, `0600`, atomic writes (R16) |
| Configuration | `vim.g.specforge.judge` (R18); `vim.g.specforge.policy` gets a rename notice and acts as off |
| Herdr | Unchanged: no new method; `pane.read` (`visible`) for the check before sending, as before |
| Validation | `tests/waiting.lua`: W1–W4, A2 unchanged; W5–W9 reworked; W10 (learning, rules view) and W11 (relaxed check) new; `tests/fixtures/fake_judge.lua`. Q-live-007 adds the `on_screen` check. Dogfooding as in the [validation guide](quickstart.md#dogfooding-after-the-amendment-sc-007). |
| Performance | A judged item is listed at once when the adapter already read the question, else when the judge answers (≤ 15 s). The rules files are read per decision and per view (a few KB). |

### Constitution Check (after the amended design)

| Principle | Result |
| --- | --- |
| I — artifact integrity | Pass. tasks.md and phase files are only read. The judge's reason and suggested kind are labelled derived; the question is labelled as reported by the agent. |
| II — local-first | Pass. The provider is contacted only for projects with the judge on, through 002's boundary. With the judge off, nothing changes from the first version. Rules and audit stay local. |
| III — deterministic coordination | Pass. Agent state still comes only from Herdr. The judge's output is validated against a schema and the screen (`on_screen`), and a pure `decide()` makes every transition. Episodes and limits come from `completion_seq` and the audit trail, also after a restart. |
| IV — bounded autonomy | Pass. The judge only points at a rule; the rule's reply is text the developer approved, recorded with the rule (the authorizing policy, by the person who made it). Unknown results, errors, time-outs, missing facts for plan rules and limits all escalate. Note: a developer may save a rule for a consequential kind of question (for example "push"); that rule is their explicit, recorded authorization, the limits apply, and the agent's own permission mode still guards the action. |
| V — isolation and security | Pass. The screen reaches the judge masked, in untrusted-data blocks; the judge never sees the replies; the question must be found on the screen; settings and rules come only from user-local state, never the repository. Tests use an isolated `HOME`, `XDG_STATE_HOME`, the fake server and the fake judge. |
| VI — evidence-based completion | Pass. Judging is marked best-effort (FR-003, FR-009). W1–W11, A2, Q-live-007 and dogfooding map every FR and SC. Two reviews at most. |
| VII — replaceable integrations | Pass. No new Herdr method. Judges are pluggable modules. New abstractions serve current requirements: the judge contract (FR-009) and the rules store (FR-018). |
| VIII — incremental delivery | Pass. The changes reuse the first version's inbox, reply path, watcher, audit and limits; the labellers and the fixed reply are removed. |

No violations; Complexity Tracking is omitted.

### Project Structure (changes)

Documentation: [research](research.md) R13–R20, [data model](data-model.md#amendment-after-dogfooding-2026-12-05), [judge contract](contracts/judge.md) (replaces the labeller contract), [rules contract](contracts/rules.md), [dashboard and views](contracts/dashboard.md#amendment-after-dogfooding-2026-12-05), [validation guide](quickstart.md#amendment-after-dogfooding-testswaitinglua-changes).

- **`lua/specforge/rules.lua`** (new): the store (R16) and the rules view (R19).
- **`lua/specforge/judges/ai.lua`, `fixed.lua`** (new) replace `lua/specforge/labellers/` (removed).
- **`lua/specforge/policy.lua`:** settings from `vim.g.specforge.judge` (R18); judge loading and calls with the time limit; `decide()` per R17; the show and auto flows with the rule; learning offer state; the D2 restore with `judge` records.
- **`lua/specforge/inbox.lua`:** `on_screen()` (R14); the judged read flow (R13: list at once with the adapter's question, or after the judge; one judge call per turn; `judging…`); the check before sending with a completion marker (R14); `m` (save as rule); the learning offer after a sent reply; judge lines in the view.
- **`lua/specforge/provider.lua`:** the `judge` schema and `judge_prompt()`; the `label` schema removed.
- **`lua/specforge/audit.lua`:** `judge` fields, `authorized_by = "judge"` (and `"policy"` read the same), `rule` records and rows, `shared-rules.jsonl`, `m` on reply rows.
- **`lua/specforge/dashboard.lua`:** `R` opens the rules view; the "Judge replied" lines and suffixes.
- **`tests/fixtures/fake_judge.lua`** (new) replaces `fake_labeller.lua`. **`tests/waiting.lua`:** W5–W11 as in the validation guide. **`tests/herdr_live.lua`:** the `on_screen` check in Q-live-007.
- **`VISION.md`:** slice 007 becomes "Waiting Agents & Reply Rules"; capability 6 mentions the judge and learned rules.
- **`specs/007-waiting-agents/verification.md`:** the dogfooding findings D1–D4 and the amendment.

### Order

1. `inbox.on_screen()` and the check before sending (W11); this alone fixes the D3 class for every agent.
2. `rules.lua` store, starter rule, validation and `rule` audit records (W8 rules part).
3. The judge contract: `fake_judge.lua`, `judges/fixed.lua`, `judges/ai.lua`, the provider `judge` schema and prompt (W7).
4. `policy.lua`: settings, `decide()`, show and auto flows with rules (W5, W6, W8).
5. The judged read flow in `inbox.lua` (R13) and the view lines (W5).
6. Learning: the offer, `m`, the save flow; the rules view and `R` (W10).
7. Audit view changes (W9), the dashboard lines, VISION.md, Q-live-007, the offline suite.
8. Dogfooding after the amendment (SC-007), then the reviews.

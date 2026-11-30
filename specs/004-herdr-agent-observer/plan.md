# Implementation Plan: Herdr Agent Observer

**Feature** 004-herdr-agent-observer · **Date** 2026-11-30 · [Specification](spec.md)

## Summary

The Feature 001 dashboard shows, under each feature, the Herdr agents working on it and their live state. It replaces "execution: unavailable".

- **Connection:** while the dashboard is open, Neovim talks to Herdr's socket directly over `vim.uv`. It uses four methods only: `ping`, `session.snapshot`, `events.subscribe` and `pane.focus`.
- **Snapshot-driven state:** the snapshot is the only source of agent state. Every event, and every reconnect after `events_lost` or a dropped stream, triggers a fresh read. A missed event therefore cannot leave a wrong state behind.
- **Placement:** each agent is placed by the FR-002 rule. A `specforge_feature` token on its pane or workspace comes first, then the checkout's branch, then `.specify/feature.json`, otherwise "feature unknown".
- **Focus key:** `f` focuses the agent's pane. That is the only change SpecForge makes in Herdr.
- **Verification:** every Herdr capability used was checked against Herdr 0.9.5 (protocol 22) on an isolated headless server. This closed the research note's open item on how lost events are signalled.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua inside Neovim 0.12.2 on macOS, bundled APIs only: `vim.uv` pipes and timers, `vim.system` for `git`, `vim.json`. Same as Features 001–003. |
| Herdr | TUI 0.9.5, API protocol 22, minimum supported 0.9.5. Socket path from `$HERDR_SOCKET_PATH`, else `vim.g.specforge.herdr_socket`, else `~/.config/herdr/herdr.sock`. See the [Herdr contract](contracts/herdr.md). |
| Storage | None new. Agent state lives in memory while the dashboard is open. The Feature 001 registry and observations are unchanged. See the [data model](data-model.md). |
| Configuration | `vim.g.specforge.herdr_socket` (optional). No other setting. |
| Validation | Headless `tests/agents.lua` against a scripted fake server built on a `vim.uv` pipe server. One live boundary check, `tests/herdr_live.sh`, under an isolated `HOME`. `tests/offline.sh` also runs the agents suite, with local Unix sockets allowed. Then dogfooding. See the [validation guide](quickstart.md). |
| Performance | A state change is shown within 2 s (FR-004). Measured: an event arrives in about 0.2 s, plus a few ms for the snapshot read, plus a 100 ms delay before reading. A `git` branch read runs only for checkouts with agents. |
| Scale | A few projects, up to about 20 Herdr panes. One subscription connection, plus one short connection per snapshot read. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. No derived text. Artifacts are read as in 001. | Agent state never changes artifacts or phase. Status text is labelled "agent-reported". |
| II — local-first | Pass. Neovim is the interface, and agents run locally in Herdr. | Talks only to a local Unix socket. Works with the internet blocked (the offline suite allows Unix sockets only). |
| III — deterministic coordination | Pass. Phase and execution state are kept separate (FR-007). | Snapshot-driven reads. `events_lost`, EOF and errors make the state uncertain until a fresh snapshot confirms it. Subscribing happens before reading, so nothing falls in the gap. Agent prose never sets a state. |
| IV — bounded autonomy | Pass. Read-only slice. | Methods are on an allow-list in `herdr.lua`. Any other method raises an error. `pane.focus` is the only request that changes anything, and it is triggered only by the user. |
| V — isolation and security | Pass. Only registered checkouts are inspected. | An agent outside registered checkouts is only counted. Agent text is sanitized and never logged. Pane output is never read. Tests use temporary repositories and a fake server, and the live check uses an isolated `HOME`. |
| VI — evidence-based completion | Pass. Two-review budget. | The validation guide maps every FR and SC to cases A1–A12, Q-live or dogfooding. Expected limitations are stated in advance. |
| VII — replaceable integrations | Pass. Herdr is reached through its published socket API only. | One boundary module and a written contract. Capabilities were verified against 0.9.5, live included. Q-live re-checks them on upgrade. No patching. No new dependency. |
| VIII — incremental delivery | Pass. One read-only slice, dogfooded on SpecForge. | Two new modules and a dashboard extension. No daemon, no persistence, no labelling action (deferred to the "start a feature" slice). |

There are no violations, so Complexity Tracking is omitted.

**Spec changes from validation:**
- FR-001 now includes Herdr's `done` state.
- User Story 2, scenario 2 now applies only when Herdr provides a status text, because the `report-agent --message` text is not in the 0.9.5 snapshot.

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Herdr contract](contracts/herdr.md) · [Dashboard changes](contracts/observer.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/herdr.lua`** (new): the integration boundary.
  - Resolving the socket, a one-request-per-connection `request(method, params, cb)` with the allow-list and timeouts, and `subscribe(subs, on_line, on_end)`.
  - Validating `ping`, snapshot and stream lines, and the version check.
  - The connection state machine: connecting, live, uncertain, unavailable and incompatible, with back-off, delayed re-reads and resubscribing when the set of panes changes.
- **`lua/specforge/agents.lua`** (new, mostly pure):
  - turning a snapshot into agent views
  - placement (FR-002): the longest checkout path, label, then branch, then current feature
  - tracking ended agents, sanitizing text, sorting
  - reading the branch and `feature.json` for checkouts that contain agents, with a read log as a test hook.
- **`lua/specforge/dashboard.lua`:**
  - start and stop the Herdr connection with the buffer's lifetime
  - the Herdr status line, the per-feature agent summary, agent rows and the "Feature unknown" group
  - the `f` key and the new hint
  - re-render on a state change while keeping the cursor on the same row ID.
- **`tests/agents.lua`** (new): the fake server and cases A1–A12.
- **`tests/herdr_live.sh`** (new): Q-live.
- **`tests/offline.sh`:** run `tests/agents.lua`, and add `(allow network* (remote unix-socket))` to the profile.
- **`tests/observer.lua`:** adjust the Feature 001 assertions that expect "execution: unavailable" so they expect "agents: Herdr unavailable" when no socket exists.

**Order:**
1. `agents.lua` placement and sanitizing, with the unit cases from A1, A2, A10 and A12.
2. `herdr.lua` against the fake server (A5–A7, A9, A11).
3. Dashboard rendering and `f` (A3, A4, A8).
4. Adjust the offline suite and the Feature 001 tests.
5. `herdr_live.sh`.
6. Dogfooding (SC-007).

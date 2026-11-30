# Research: Herdr Agent Observer

Date: 2026-11-30. Input: [research note](../../docs/research/2026-11-29-herdr.md) and the [spec](spec.md).

Under constitution VII, every capability below was checked against the installed **Herdr 0.9.5, API protocol 22, schema version 1**, both in the bundled schema (`herdr api schema --json`) and on a running server. The live probes ran in two places:

- a headless Herdr server (`herdr server`) under a temporary `HOME`, kept apart from the maintainer's own session, used for every probe that writes
- the maintainer's own session, used only for `ping` and `session.snapshot` (read only).

## R1 — Where the coordinator runs

- **Decision:** inside Neovim, as Lua on `vim.uv` pipes (Unix sockets). There is no separate process.
- **Rationale:**
  - The clarification (Session 2026-11-30) limits agent state to the time the observer is open. A process that outlives Neovim would therefore add nothing.
  - "Recovering the last confirmed state" (constitution III) means re-reading Herdr's snapshot, which Neovim can do on every open.
  - `vim.uv` is bundled, so no new dependency is needed.
- **Alternatives considered:** a separate daemon process. It keeps listening while Neovim is closed, but that only matters for alerts, which belong to the inbox (slice 005). Revisit it there.

## R2 — Reading the state: snapshot-driven

- **Decision:** `session.snapshot` is the only source of agent state. An event never updates the state on its own. It only schedules a re-read of the snapshot, delayed 100 ms so that bursts of events cause a single read.
- **Rationale:**
  - The snapshot holds everything one read needs: `version`, `protocol`, `workspaces[]` (with `tokens` and `worktree`), `panes[]` (with `cwd`, `foreground_cwd`, `tokens`, `agent_status` and `state_labels`) and `agents[]`.
  - Applying events one by one would mean copying Herdr's own state machine.
  - With snapshot-only reads, a missed or reordered event can never leave a wrong state behind. Herdr itself recommends re-reading the snapshot after losing events (R4).
  - Measured: events arrive about 0.2 s after a change. On the maintainer's session (2 panes) a snapshot takes a few milliseconds. Together this is well inside the 2-second limit (FR-004).
- **Alternatives considered:** keeping state up to date from event payloads alone. It needs less I/O, but has more ways to fail and duplicates Herdr's logic.

## R3 — Subscribing to events

Verified facts:

- `events.subscribe` takes `{subscriptions: [{type, ...}]}`. The reply is `{"result":{"type":"subscription_started"}}`, after which the same connection streams one JSON envelope per line: `{"event": ..., "data": ...}`.
- Every other request is **one request per connection**: the server closes the connection after replying.
- `pane.agent_status_changed` **requires a `pane_id`**, so there is one subscription per pane. The events for whole-session changes need no pane ID. Among them, `pane.updated` did **not** fire when an agent's state changed.
- Event names are not written consistently. Subscriptions use dots (`pane.agent_status_changed`), while event envelopes use either dots or underscores (`pane_agent_detected`, `pane_exited`).

- **Decision:**
  - Subscribe to these session-wide events: `pane.created`, `pane.closed`, `pane.exited`, `pane.agent_detected`, `pane.moved`, `workspace.metadata_updated`, `workspace.closed`.
  - Add one `pane.agent_status_changed` subscription for every pane in the latest snapshot.
  - When the set of panes changes, open a new subscription with the new pane list first, then close the old one, then re-read the snapshot. The order closes the gap between the two subscriptions.
  - Any event, whatever its name, triggers the delayed re-read. Event names are compared after replacing `_` with `.`.
- **Rationale:** these are the fewest subscriptions that cover a change of state, an agent appearing or being released, a pane opening, closing or moving, and a change of labels.
- **Note:** a pane label (`pane.report_metadata`) has no subscribable event of its own, so a change of pane label is noticed at the next re-read. That re-read happens on any other event and on reconnect. The spec's 2-second limit covers changes of agent state, not changes of label. This is recorded as an expected limitation.

## R4 — How event loss is signalled (closes the research note's open item)

- **Verified on a running server:** a subscriber that stopped reading while 3,000 events were sent received 270 of them. It then received `{"id":"sub","error":{"code":"events_lost","message":"event subscription fell behind retained history; resubscribe and resync with session.snapshot"}}`, after which the stream closed.
- The `events_lost` code does **not** appear in the bundled schema. It is part of the contract only through this probe and Herdr's documentation. The live boundary test (Q-live in [quickstart](quickstart.md)) checks it again for each Herdr version.
- **Decision:** treat any of `events_lost`, any other `error` on the subscription stream, the stream closing (EOF) or a failed connection as "events may have been missed":
  1. Mark every agent as uncertain.
  2. Reconnect after a delay of 0.5, 1, 2, 5 and then 10 seconds (no longer than 10 s), resubscribe, then re-read the snapshot.
  3. Mark the agents confirmed again only after that read succeeds.
- **Rationale:** this matches FR-005 and constitution III exactly. Subscribing before reading means no event falls in the gap.

## R5 — Agent states and status text

- **Verified:**
  - `AgentStatus` is one of `idle`, `working`, `blocked`, `done` or `unknown`. `done` was missing from the research note, and the spec (FR-001) now includes it.
  - `pane.report_agent` from outside the pane is released within about 1 s (`pane_agent_detected` with `released: true` and a `final_status`), because Herdr checks the pane's real process. Real agents are detected from the screen or report through their own hooks.
  - The `--message` text passed to `report-agent` does **not** appear in `session.snapshot`.
- **Decision:**
  - Show the five states as Herdr reports them.
  - The only status text shown is `state_labels[<current status>]` of the pane, when it is set. It is labelled as agent-reported. The spec's User Story 2, scenario 2 now says "when Herdr provides one".
  - **Ended** is SpecForge's own state: an agent seen earlier in this observer session whose pane still exists but is no longer an agent. When the pane is gone, the agent is removed. In practice a program that exits usually closes its pane too (verified: `pane_exited`, then the pane disappears from the snapshot).
- **Rationale:** a snapshot cannot tell what *was* an agent, so the observer remembers that in memory while it is open. After the observer is reopened, ended agents are not shown, because the snapshot is the truth.

## R6 — Labels (FR-002, step 1)

- **Verified:**
  - Panes and workspaces carry `tokens`, a map whose keys match `^[A-Za-z0-9_-]{1,32}$` (at most 32 entries).
  - `pane.report_metadata` and `workspace.report_metadata` set them, and the tokens stay after the reporter disconnects.
  - Tokens from different `source`s merge into one map, and the last write wins.
  - The CLI form that works is `herdr pane report-metadata <PANE_ID> --source manual --token specforge_feature=004`, with the pane ID **first**. Putting options before the ID gave `unknown option`, and `--token=` is not accepted.
- **Decision:** the label is the token **`specforge_feature`**. Its value is a feature number (`004`) or a full feature folder name (`004-herdr-agent-observer`). The pane's token is checked before the workspace's.
- **Alternatives considered:** the workspace's display label (free text the user may rename for other reasons), and `state_labels` (meant for status text).

## R7 — Branch and current feature (FR-002, steps 2–3)

- **Decision:**
  - **Branch:** `git -C <checkout> symbolic-ref --short -q HEAD`, run through `vim.system`, only for registered checkouts that currently contain an agent. A detached HEAD gives no branch.
  - **Current feature:** the `feature_directory` field of `<checkout>/.specify/feature.json`. The file is read within the checkout, like Feature 001's artifacts.
  - Both are read on every snapshot cycle, so a branch switch is picked up at the next update.
- **Rationale:**
  - For a linked worktree, `.git` is a file that points into the main repository's `.git`. Asking `git` handles every layout without reading files outside the checkout. Git is already a precondition for Spec Kit.
  - The call is local and quick, and runs only where agents are.
- **Alternatives considered:**
  - Reading `.git/HEAD` by hand. It breaks for linked worktrees.
  - `WorkspaceInfo.worktree`. It is present only for workspaces Herdr created from a worktree, and it carries no branch.

## R8 — Which checkout an agent is in

- **Decision:**
  1. Use the pane's `foreground_cwd`, or `cwd` when that is missing.
  2. Canonicalize it with `uv.fs_realpath`.
  3. Pick the registered checkout that contains it with the **longest** path. Linked worktrees can be nested inside the main checkout, for example under `.claude/worktrees/`, and the longest match picks the worktree.
  4. If no registered checkout contains it, the agent is counted as "outside registered projects" and nothing about it is read (FR-003).
- **Own pane:** the pane whose ID equals Neovim's `$HERDR_PANE_ID` is never listed (FR-012).

## R9 — Connecting, version and compatibility

- **Socket path:** `$HERDR_SOCKET_PATH`, which Herdr sets in its panes, so SpecForge connects to the session it runs in. Otherwise `vim.g.specforge.herdr_socket`, otherwise `~/.config/herdr/herdr.sock`.
- **Version:** `ping` returns `{type:"pong", version, protocol, capabilities}`.
  - Minimum supported: **0.9.5**. Below that the observer reports "Herdr <found> found; SpecForge needs 0.9.5 or later".
  - Any protocol is accepted, but every response is checked against the fields this slice uses ([contract](contracts/herdr.md)). Any mismatch shows "incompatible Herdr interface" with the field that failed, and no agent data. This keeps working on newer releases that stay compatible, and fails visibly otherwise.
- **Herdr missing or not running:**
  - socket file missing → "Herdr is not running (no socket at …)"
  - `ENOENT` or `ECONNREFUSED` when connecting → "Herdr is not reachable"
  - no `herdr` on `PATH` is not checked, because SpecForge uses only the socket.
- **Only allowed methods:** the boundary module sends only `ping`, `session.snapshot`, `events.subscribe` and `pane.focus` (FR-008). The method `agent.focus` exists too, but `pane.focus` takes the stable pane ID.

## R10 — Untrusted text

- **Decision:** before an agent name, a workspace label, a status text or a token value is shown:
  - strip control characters (C0, C1, ESC) and newlines
  - shorten it to 80 characters, ending in `…`
  - never interpret it.
  - Token values that are not a feature name fail validation (FR-002) and are never used as paths.
  - Pane output is never read.
  - Agent text is never logged. SpecForge has no log file, and messages name only IDs and reasons.

## R11 — Testing (lean, constitution VI and maintainer preference)

- **Decision:**
  - **`tests/agents.lua` (headless):** a scripted fake Herdr server inside the test, built on a `vim.uv` pipe server with a temporary socket. It covers SC-001 to SC-006 in about 12 cases.
  - **`tests/herdr_live.sh`:** one boundary check against a real Herdr headless server under a temporary `HOME`. It re-verifies R3 to R6 and `pane.focus`. It is skipped with a notice when `herdr` is not installed.
  - **`tests/offline.sh`:** also runs `tests/agents.lua`. Its sandbox profile now allows local Unix sockets, `(allow network* (remote unix-socket))`. Verified: with this profile a Unix socket connects while `https://example.com` still fails.
  - **SC-007:** dogfooding.
- **Rationale:** the fake server makes timing, lost events and bad input repeatable. A single live check keeps the contract honest without relying on the maintainer's session.

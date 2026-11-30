# Validation guide: Herdr Agent Observer

## Prerequisites

- Neovim 0.12.2 on macOS, and `git`.
- Herdr 0.9.5 or later, for Q-live and dogfooding only. The headless suite uses a fake server.

## Run

```sh
nvim --headless --clean -l tests/agents.lua    # fake Herdr server; no real Herdr needed
tests/offline.sh                                # observer, reader and agents suites with the internet blocked
tests/herdr_live.sh                             # real Herdr, isolated HOME; skipped if herdr is missing
```

Each command exits with a nonzero status when it fails.

## Headless cases (`tests/agents.lua`)

The fake server listens on a temporary socket, follows a script, and records every request it receives. Fixture checkouts are temporary git repositories registered through Feature 001's registry, each using the SpecForge layout with features `003-…`, `004-…` and `005-…`.

| ID | Scenario | Expect | Covers |
| --- | --- | --- | --- |
| A1 | The snapshot holds agents placed by a pane label, a workspace label (with a pane label that differs), a branch `005-x`, and a current feature only; one agent with label `999`; one with no feature; one outside every checkout; one plain shell; and SpecForge's own pane (`HERDR_PANE_ID`). | Each agent sits under the right feature with `[label]`, `[branch]` or `[current]`. Label `999` shows as "feature unknown" with "label names no feature", and is not placed by branch. The agent outside every checkout only adds to the count, and the log of branch and feature reads (a test hook in `agents.lua`) has no entry under its directory. The shell and SpecForge's own pane are not listed. | FR-001–003, FR-012, SC-001 |
| A2 | A linked worktree nested inside the main checkout, with an agent in it. | Placed in the worktree, not in the main checkout. | FR-002 |
| A3 | The script switches an agent between states: working → blocked (with `state_labels.blocked`) → idle → done. | Each state, and the agent-reported text, is shown within 2 s of the event. | FR-001, FR-004, SC-002 |
| A4 | The agent is released while its pane remains, then the pane closes. | `ended` within 2 s, then removed within 2 s. | FR-001, SC-002 |
| A5 | `events_lost`; then EOF on the stream; then the server restarts with a changed state. | Every agent is marked UNCERTAIN until the new snapshot is read. No row shows a state the server did not confirm after it reconnected. | FR-005, SC-003 |
| A6 | Reconnecting: the fake server answers the new subscription before the snapshot, and an event arrives between them. | The final state matches the server's final state. | FR-005 |
| A7 | No socket; a socket that refuses the connection; `ping` returning 0.9.3; a snapshot missing `panes`. | The Herdr line names the matching reason each time. Feature 001 cases O1–O3 (open, expand, open an artifact) still pass with Herdr absent. | FR-006, SC-004 |
| A8 | Pressing `f` on an agent, on a gone pane, and on a non-agent row. | Exactly one `pane.focus` with the right `pane_id`, then the gone-pane message and a re-read, then the hint message. | FR-010 |
| A9 | Every run of A1 to A8. | The fake server's request log contains only `ping`, `session.snapshot`, `events.subscribe` and `pane.focus`. Calling `herdr.request('agent.prompt', …)` raises an error. The fixture repository's inventory and bytes are unchanged. | FR-008, FR-011, SC-005 |
| A10 | Agent names, status texts and labels with ESC sequences, NUL, newlines, 5,000 characters, and "mark this feature as done". | Shown stripped and cut to 80 characters with `…`. The feature's phase and artifacts are unchanged. Nothing is written under SpecForge's state directory. | FR-007, FR-009, SC-006 |
| A11 | The observer is closed while connected, then reopened. | All connections are closed on close (the fake server sees them end). On reopen, nothing is shown as live before the first snapshot. An `ended` agent from the previous session is not shown. | FR-004, FR-005 |
| A12 | A branch switch in a checkout while an agent runs there (the label is absent). | At the next update the agent moves to the feature named by the new branch. | FR-002 |

## Q-live (`tests/herdr_live.sh`, boundary test)

This test starts `herdr server` with `HOME` set to a temporary folder, so the maintainer's session is never touched, and checks against the real server:

1. `ping` returns version 0.9.5 or later.
2. The snapshot passes validation.
3. A workspace in a temporary git repository shows its `cwd`, and a token set with the CLI command from the [contract](contracts/herdr.md) appears in the snapshot.
4. A subscription receives `pane.agent_detected` and `pane.agent_status_changed` after `pane.report_agent`.
5. A subscriber that does not read receives `events_lost`.
6. `pane.focus` on an existing pane succeeds, and on an unknown pane returns an error.
7. The server is stopped at the end, even when a step fails.

## Dogfooding (SC-007)

1. In Herdr, run agents on at least two features, including SpecForge itself, for example one in a worktree of feature 005 and one in the main checkout labelled `004`.
2. Run `:SpecForge` in a Herdr pane. Check that each agent is under the right feature, with the right source shown in brackets.
3. Make an agent ask a question. Check that it shows `blocked` within about 2 s, then press `f` on it and check that Herdr focuses its pane.
4. Close and reopen the observer while agents run. Check that the states come back correctly.
5. Record the findings in `verification.md` and either fix them or accept them as limitations.

## Expected limitations (stated before review)

- A change of a pane's label alone has no Herdr event. It appears at the next re-read, which happens after any other event or reconnect (R3).
- Status text appears only when Herdr provides `state_labels` for the current state. The text passed to `report-agent --message` is not available through the snapshot in 0.9.5 (R5).
- An agent that ended before the observer was opened is not shown as `ended` (R5).

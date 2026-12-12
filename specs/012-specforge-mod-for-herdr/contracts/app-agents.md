# Contract: Herdr-app agents in SpecForge (`lua/specforge/hcore.lua`)

## Read

- When: every 3 s while the dashboard is open, and once when it opens. Not from the background watcher (the inbox does not use app agents).
- Precondition: `hc` is executable, **and** a connection to the core's socket succeeds; close it at once. Every `hc` call starts a stopped core, so with no reachable socket SpecForge runs no `hc` at all (research R5). Socket: `vim.g.specforge.hc_socket`; else `$HC_SOCKET`; else `$XDG_RUNTIME_DIR/herdr-core/<s>.sock`; else `<$XDG_STATE_HOME or ~/.local/state>/herdr-core/<s>/<s>.sock`, where `<s>` is `$HC_SESSION` or `default`. Every `hc` call is given `HC_SOCKET=<that path>`, so it reaches the socket the probe checked and never resolves its own (Review 1 L1).
- Calls: `hc ls --json`, then `hc get <address> --json` for each terminal with a `status` (labels are only there). Timeout 5 s each, no stdin, environment inherited plus `HC_SOCKET`. No other `hc` subcommand.
- Failure (missing, timeout, non-zero, bad JSON): no message; the app part of the snapshot is empty after one more failed poll.

## Merge

`hcore.records(json) -> panes, agents` returns pane-shaped records ([data model](../data-model.md)) and matching `agents[]` entries; the dashboard appends them to the TUI snapshot (or to an empty snapshot when the TUI is offline) before `agents.build`. Placement, sorting and roll-up are 004/010's, unchanged.

## Display

- App agent rows show `app` after the agent name (US3 scenario 5).
- With the TUI offline and the app's core up, the header keeps today's "Herdr unavailable" for the TUI and still shows app agents and their counts.
- While any app agent is blocked, TUI live or not, the header adds: "N Herdr-app agent(s) blocked: answer in the Herdr app; SpecForge cannot answer it/them yet" (Review 1 S4).

## Refusals (FR-015)

| Entry point | On an app view |
| --- | --- |
| Inbox feed (`_feed_inbox`) | skipped: never an inbox item, never judged |
| Focus agent, close workspace, answer, start with agent (any dashboard key acting on the row or its workspace) | refuse before any request: "Herdr-app agent: <action> needs the Herdr TUI" |
| Close workspace (`X`) on a feature row, TUI live, while an app agent placed under that feature is working or blocked | refuse, checked before and after the name prompt, with nothing sent: "agent <name> (pane app:tN) is <state> in the Herdr app" (Review 1 S2) |
| TUI-only feature actions (`n`, `w`, `A`, `X`, answering in the inbox) while the TUI is offline and app agents are shown | refuse before any request: "<action> needs the Herdr TUI; agents in the Herdr app are shown read-only" (US3 scenario 4) |

SpecForge sends nothing to herdr-core: no `send`, `keys`, `label`, `run`, `kill`.

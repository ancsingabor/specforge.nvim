# Observer changes: agents in the dashboard

These are changes to Feature 001's dashboard. Everything not listed here stays the same, including the rule that refreshing artifacts (`r`) happens only on request.

## Keys

| Key | Row | Action and observable result |
| --- | --- | --- |
| `f` | an agent row | Ask Herdr to focus that agent's pane (FR-010). If the pane is gone: message "Agent pane <id> is gone" and a re-read of Herdr's state. On any other row: message "Put the cursor on an agent to focus it". |

The hint line becomes: `[j/k] move  [Enter] expand/open  [f] focus agent  [a] add  [d] discover  [r] refresh  [x] remove  [v] vocabulary  [q] close`.

## Lines

A Herdr status line comes under the hint line. It always has one of these forms:

```text
Herdr 0.9.5 · live · 3 agents · 1 outside registered projects
Herdr 0.9.5 · UNCERTAIN — events lost; re-reading
Herdr: unavailable — Herdr is not running (no socket at ~/.config/herdr/herdr.sock)
Herdr: incompatible — Herdr 0.9.3 found; SpecForge needs 0.9.5 or later
```

Until Herdr has answered for the first time after opening, the line reads `Herdr: connecting…` and the feature summaries read `agents: connecting…`.

On each feature line, ` · execution: unavailable` is replaced by a summary of the agents' states:

```text
    ▸ 004-herdr-agent-observer  plan — evidence complete · observed 12:04 · agents: 1 blocked, 1 working
    ▸ 003-refine-summarization  accepted — … · agents: none
```

When Herdr is not `live`, the summary shows the connection's status instead, for example `· agents: Herdr unavailable` or `· agents: uncertain`.

Under an expanded feature, `Execution status: unavailable …` is replaced by one row per agent:

```text
        Agent claude (pane w1:p2)  blocked  "Keep old summaries?" (agent-reported)  [label]
        Agent codex  (pane w1:p3)  working                                          [branch]
        Agent claude (pane w2:p1)  ended                                            [current]
        Agent claude (pane w1:p4)  working  UNCERTAIN — events lost; re-reading      [label]
```

With no agents, the feature shows `No agent is working on this feature.` When Herdr is not observed (connecting, unavailable or incompatible), it shows `Agents: not observed (<Herdr line>)` instead, so the absence of agents is never claimed without a confirmed snapshot.

Under an expanded project, after its features, comes a group for agents the rule could not place:

```text
    Feature unknown
        Agent claude (pane w3:p1)  working  — no label, branch "main" names no feature, no current feature
        Agent codex  (pane w3:p2)  idle     — label "07" names no feature
```

## Rules

- Agent rows have the row kind `agent`, with `pane_id` set. The project's and the feature's expand state work as before.
- All agent text is sanitized as in [research](../research.md) R10.
- **Order:** within a feature, agents are sorted by state (blocked, working, idle, done, unknown, ended), then by pane ID.
- **Re-rendering:** the dashboard re-renders when Herdr's state changes. The cursor stays on the same row ID, and on the nearest row if that row disappeared.
- **Opening and closing:**
  - Opening the dashboard starts the Herdr connection, and closing it (`q` or wiping the buffer) stops it.
  - Herdr is read in parallel with Feature 001's refresh on open. Neither waits for the other.

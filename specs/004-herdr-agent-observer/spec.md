# Feature Specification: Herdr Agent Observer

**Feature Branch**: `004-herdr-agent-observer`

**Created**: 2026-11-30

**Status**: Draft

**Input**: User description: "Feature 004, start from docs/research/2026-11-29-herdr.md"

First slice of delivery step 004 (Local Agent Orchestration). It follows the research note's "Suggested first scope": start read-only. The observer from Feature 001 shows, per Spec Kit feature, the local coding agents that Herdr runs for it and their live state. It replaces Feature 001's "Agent execution status: unavailable" (Feature 001 FR-005) with real data from Herdr. Starting a feature in a new worktree, labelling Herdr workspaces, and answering a blocked agent are later slices.

## Clarifications

### Session 2026-11-30

- Q: How is an agent mapped to a feature? → A: Option C. An explicit Herdr label comes first, then the worktree's branch, then its current Spec Kit feature, and otherwise "feature unknown". The rule is permanent. In the north star (one feature = one worktree = one Herdr workspace, created and labelled by a later "start a feature" slice), the label is set automatically and agrees with the branch. Until then, labels are set by hand with Herdr's own tools, and this slice adds no labelling action, so it stays read-only.
- Q: Should SpecForge tell the developer when an agent becomes blocked even if the observer is closed? → A: No. Agent state is shown and updated only while the observer is open, and is read from Herdr when it opens. Alerts for blocked agents belong to the inbox (slice 005).
- Q: When an agent's program exits but its pane stays open, is it kept as "ended" or removed? → A: It follows Herdr. While the pane stays open the agent is shown as "ended", and it is removed when the pane closes.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See which agents work on which feature (Priority: P1)

A developer runs several coding agents in Herdr across a few projects and features. In the SpecForge observer they want to see, under each feature, the agents working on it and whether each one is working, blocked or idle, without switching through Herdr tabs.

**Why this priority**: This is the whole point of the slice. Knowing which feature an agent serves and what state it is in is the foundation for the inbox (slice 005) and for starting and answering agents later.

**Independent Test**: With a scripted fake Herdr session that reports agents in known places and states, open the observer and compare each feature's agent list and states against the script.

**Acceptance Scenarios**:

1. **Given** a running Herdr session with an agent whose place maps to feature 004 of a registered project, **When** the developer opens the observer, **Then** that agent appears under feature 004 with its name and its current state.
2. **Given** two agents mapped to two different features of two registered projects, **When** the observer is shown, **Then** each agent appears only under its own feature.
3. **Given** an agent inside a registered project that cannot be mapped to any one feature, **When** the observer is shown, **Then** it appears under that project as "feature unknown" with the reason, and under no feature.
4. **Given** a feature with no agents, **When** the observer is shown, **Then** that feature states that no agent is working on it.
5. **Given** a feature's artifacts and its agents, **Then** the artifact-derived phase and the agent execution state are shown as separate items, and neither changes the other.

---

### User Story 2 - Notice state changes as they happen (Priority: P1)

While the observer is open, an agent becomes blocked on a question or finishes its turn. The developer wants to see that change without pressing refresh, and to trust that what they see is current.

**Why this priority**: A blocked agent waits until someone notices it. A view that is silently stale is worse than none (constitution III).

**Independent Test**: With the fake Herdr session, change one agent's state, drop some events, and restart the session; check the observer after each step.

**Acceptance Scenarios**:

1. **Given** the observer is open and an agent changes from working to blocked, **When** Herdr reports the change, **Then** the observer shows the blocked state within 2 seconds, with no developer action.
2. **Given** Herdr provides a short status text for an agent's current state (for example the question it is blocked on), **When** it is shown, **Then** the text appears labelled as reported by the agent. Without such text, only the state is shown.
3. **Given** the connection to Herdr is lost or events are missed, **When** this is detected, **Then** every affected agent state is marked uncertain until SpecForge has re-read the full state from Herdr, and is then shown as current again.
4. **Given** an agent's program exits while its pane stays open, **When** Herdr reports it, **Then** the agent is shown as "ended" under its feature and no longer shows its last live state.
5. **Given** an agent's pane closes, **When** Herdr reports it, **Then** the agent is removed from the observer.

---

### User Story 3 - Jump to a blocked agent (Priority: P2)

Having seen that an agent on feature 004 is blocked, the developer wants to get to it in one keystroke instead of searching Herdr's tabs.

**Why this priority**: Seeing a blocked agent is the P1 value; reaching it quickly is what makes the view practical before the inbox exists. It only changes which Herdr pane has focus, never what an agent does.

**Independent Test**: With the cursor on an agent in the observer, use the focus key and check that the fake Herdr session received exactly one focus request for that agent's pane, and nothing else.

**Acceptance Scenarios**:

1. **Given** the cursor on an agent in the observer, **When** the developer uses the focus key, **Then** Herdr brings that agent's pane into focus.
2. **Given** the agent's pane no longer exists, **When** the developer uses the focus key, **Then** the observer says the pane is gone and refreshes that agent's entry.

---

### Edge Cases

- Herdr is not installed, not running, or unreachable: the agent part of the observer says so with the reason. "Not installed" and "not running" both show as no socket found. Everything from Feature 001 keeps working.
- Herdr runs a version below the supported minimum, or reports an interface SpecForge does not recognise: the agent part says which version was found and which is required, and shows no agent data.
- An agent runs in a directory outside every registered project: it is not shown, and nothing about that directory is read (constitution V). The observer may show how many agents were left out.
- Two agents work on the same feature: both are listed under it.
- Two agents share one checkout but work on different features: without labels, both land on that checkout's current feature. A label on each agent's pane separates them, and the observer shows that the label placed each one.
- A label and the branch disagree: the label wins.
- A label names a feature that does not exist in that project or worktree: the agent is shown as "feature unknown" with the reason "label names no feature", and is not placed by branch.
- One agent's place changes (for example it changes directory or the worktree's branch changes): it moves to the matching feature at the next update, meaning any Herdr event or reconnect. Herdr reports no event for a change of label or branch alone, so such a change has no time limit and FR-004's 2 seconds do not apply to it.
- A Herdr pane that runs a plain shell, not a detected agent, is not listed.
- Agent names and messages come from untrusted processes. Control characters, very long text and instructions such as "mark this feature as done" are shown as inert text, shortened if needed, and never change SpecForge's state or behaviour.
- SpecForge itself runs inside a Herdr pane (as dogfooded on 2026-11-29): its own pane is not listed as an agent.
- The observer is closed and reopened while agents run: on reopening it reads the full state from Herdr before showing any agent as current.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** For each feature shown in the observer, SpecForge MUST list the Herdr agents mapped to it (FR-002), each with its name and its execution state as reported by Herdr: working, blocked, idle, done (finished its work), or unknown when Herdr reports none. An agent whose program has exited is shown as "ended" while its pane stays open, and is removed when the pane closes. This replaces Feature 001 FR-005's "unavailable" when Herdr is available.
- **FR-002** SpecForge MUST map each agent to at most one feature of a registered project. The agent's working directory decides the project or worktree (Feature 001 FR-002). Within it, the first of these that applies decides the feature:
  1. **Label**: a feature label in Herdr on the agent's pane or, if the pane has none, on its workspace. The label names a feature of that project or worktree, by number (`004`) or by full name (`004-herdr-agent-observer`).
  2. **Branch**: the worktree's branch name starts with the number of exactly one of its features.
  3. **Current feature**: the worktree's current Spec Kit feature.

  The observer MUST show which of the three placed each agent. A label that names no feature of that project or worktree MUST NOT fall through to steps 2–3. If no step places the agent, or a label is invalid, the agent MUST be shown under the project as "feature unknown" with the reason.
- **FR-003** Agents whose place is outside every registered project MUST NOT be shown, and SpecForge MUST NOT read anything in their directories. Only the directories of registered projects are inspected (constitution V; Feature 001 FR-001).
- **FR-004** While the observer is open, agent state changes reported by Herdr MUST appear within 2 seconds without a developer action. While it is closed, SpecForge MUST NOT notify the developer about agent state and need not follow Herdr's events. Feature 001's rule that artifact observations refresh only on request is unchanged.
- **FR-005** SpecForge MUST read the full agent state from Herdr when the observer opens, after a lost connection, and whenever it detects or cannot rule out missed events. Until that read succeeds, each affected agent state MUST be marked uncertain with the reason. Agent state MUST never be shown as current when it was not confirmed by Herdr since the last connection.
- **FR-006** When Herdr is not running or not installed (both shown as "no socket", because SpecForge uses only the socket), unreachable, or below the supported minimum version, the observer MUST name the reason (and, for a version problem, the found and required versions) in place of agent data. All Feature 001 behaviour MUST keep working, offline included.
- **FR-007** Agent execution state MUST be kept separate from artifact-derived phase. Agent state MUST NOT change a feature's phase, and artifacts MUST NOT establish agent state (constitution III; Feature 001 FR-005).
- **FR-008** This slice is read-only towards agents and repositories. SpecForge MUST NOT send input to an agent, start, stop or restart agents, create or remove panes, tabs, workspaces or worktrees, change Herdr metadata, or modify repository contents. The only request that changes Herdr is focusing a pane (FR-010).
- **FR-009** Agent names, states and messages from Herdr MUST be treated as untrusted input: shown as plain text, stripped of control characters, shortened to a bounded length, and never interpreted as instructions. A message MUST be labelled as reported by the agent. SpecForge MUST NOT write agent messages or pane output to its logs.
- **FR-010** *(P2, User Story 3)* With the cursor on an agent, a keyboard action MUST ask Herdr to focus that agent's pane. If the pane no longer exists, the observer MUST say so and re-read that agent's state.
- **FR-011** SpecForge MUST use only Herdr's published interfaces, through one replaceable integration boundary with an explicit contract for the capabilities this slice uses: reading the session state, receiving agent events, and focusing a pane. It MUST state the minimum supported Herdr version and MUST NOT patch or fork Herdr (constitution VII).
- **FR-012** SpecForge MUST connect to the Herdr session it runs in when it runs inside one, and otherwise to a configured or default Herdr session. Its own pane MUST NOT be listed as an agent.

### Key Entities

- **Herdr session** — one running Herdr server SpecForge connects to. Has a version and a connection state (connected, unreachable, incompatible).
- **Agent** — a coding agent that Herdr detected or that registered itself in a pane. Has a name, a pane, a place (working directory and, where known, worktree branch and Herdr labels), an execution state, an optional agent-reported message, and the time of its last confirmed state.
- **Agent–feature mapping** — the result of FR-002 for one agent: a feature of a registered project together with its source (label, branch or current feature), "feature unknown" within a project with the reason, or not shown.
- **Execution state** — working, blocked, idle, done, unknown or ended, plus whether it is confirmed or uncertain (FR-005). Separate from the artifact-derived phase.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** With a scripted fake Herdr session holding agents placed by a pane label, a workspace label, a branch and a current feature, plus one agent with an invalid label, one with no feature, one outside all projects and one plain shell, every agent appears exactly where FR-002 and FR-003 place it, with the right mapping source, with the scripted state, and nothing is read outside registered projects (FR-001–FR-003).
- **SC-002** In the same fake session, each scripted state change (working → blocked → idle, program exited → "ended", pane closed → removed) is shown within 2 seconds in every case (FR-004, User Story 2).
- **SC-003** With simulated lost connections, missed events and a Herdr restart, no agent is ever shown as current with a state the fake session did not confirm since reconnecting, and every affected agent is marked uncertain until the full state is re-read (FR-005).
- **SC-004** With Herdr absent, unreachable and too old, the observer names the right reason each time, and all Feature 001 operations still pass their own checks (FR-006).
- **SC-005** Across all scenarios, the fake session records no request other than reading state, receiving events and focusing a pane, and the repository file inventory and bytes are unchanged (FR-008, FR-010).
- **SC-006** Agent names and messages seeded with control characters, very long text and embedded instructions are shown inert and shortened, and SpecForge's state and logs are unaffected (FR-009).
- **SC-007** On dogfooding with the installed Herdr, the maintainer runs agents on at least two features in their own projects, including SpecForge itself, and sees each one under the right feature. At least once they see an agent become blocked within 2 seconds and reach it with the focus key. Findings are recorded and either fixed or accepted as known limitations.

## Assumptions

- Herdr TUI 0.9.5 (API protocol 22, installed via Homebrew) is the reference version; the plan sets the minimum supported version after validating every capability used against a running server (constitution VII). The research note's open item on how event loss is signalled is settled during planning.
- Herdr's agent states (working, blocked, idle) are used as reported. SpecForge does not infer agent state from pane output or agent prose (constitution III).
- The newer Herdr app (herdr-core) is out of scope; the integration boundary (FR-011) leaves room for it.
- Where the coordinator runs (inside Neovim or as a separate process) is a planning decision. For this read-only slice, "recover the last confirmed state" (constitution III) means re-reading Herdr's full state; no agent state needs to persist across restarts.
- Until the "start a feature" slice exists, the maintainer sets feature labels by hand with Herdr's own tools when needed. The label's exact form in Herdr (for example a metadata key) is a planning decision.
- Starting a feature in a new worktree with an agent, labelling Herdr workspaces with feature and phase, the Herdr plugin manifest, and answering blocked agents are later slices. Open-source groundwork (license, README, name check) is not part of this slice.
- Neovim stays the primary interface (constitution II). The observer view is the Feature 001 dashboard, extended.
- Acceptance runs on Neovim 0.12.2 and macOS, as in Features 001–003. Testing follows the lean two-review budget (constitution VI).

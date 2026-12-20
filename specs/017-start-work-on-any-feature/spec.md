# Feature Specification: Starting Work on Any Feature

**Feature Branch**: `017-start-work-on-any-feature`

**Created**: 2026-12-20

**Status**: Draft

**Input**: User description: "Starting work on any feature (refinement after the 2026-12-19 playground; findings P2, P5).

Context: `n` → \"Start with agent\" does everything in one step for a new feature. But in the
playground session, existing work needed manual steps:
- Worktrees created outside SpecForge (plain `git worktree add`, or by an agent) were invisible
  under their registered project. The project even said \"No features: no feature folders under
  specs/.\" while its worktrees held three features. The maintainer had to run `d` on the
  `.worktrees` folder (P2).
- On an existing feature, `w` opened a workspace with a blank shell tab, and `A` then added a
  second tab for the agent. `A` without a workspace refused (\"press w first\") (P5). No earlier
  decision required that: 005 FR-007 covered only features with a workspace, and 008 only made
  the refusal visible.

User stories:
- P1: Under a registered project I see its Git worktrees that hold Spec Kit features even if
  they are not registered yet, dimmed. One key registers the one under the cursor, and another
  registers all of them.
- P1: `A` on a feature without a workspace opens the workspace and starts the agent in its first
  pane, in one step, after one confirmation.
- P2: `A` on a feature whose workspace's first pane is an idle, empty shell starts the agent in
  that pane instead of adding a tab. A second `A` still adds a tab, for a second agent.
- P2: The main checkout's \"No features\" line no longer misleads when its worktrees below hold
  features (reworded, or hidden).

Requirements:
- Listing unregistered worktrees reads Git only (`git worktree list`, read-only), never opens
  or registers anything by itself, and never reads folders outside the registered project's
  worktree list (constitution: only approved folders are read). Registering asks for
  confirmation, as `a` does.
- `A` keeps the 008 decision: a blank agent, with no start line typed. Only `n` types the
  `/speckit-specify` line.
- \"Idle, empty shell\" is decided by the adapter or Herdr's state. When in doubt, a new tab is
  used, so nothing typed is ever lost.
- One action at a time (006); every step is recorded in `actions.jsonl` as in 005.

Acceptance:
- Create two worktrees with plain git under a registered project: both appear dimmed; register
  one, then all.
- `A` on a feature without a workspace: one confirmation, one workspace, the agent in its first
  pane, no blank tab.
- `A` again on the same feature: a second tab with a second agent.

Out of scope: styling of the dimmed rows (slice D); the help text that explains this (slice D,
`?` page)."

## Context

`n` → "Start with agent" starts a new feature in one step: worktree, workspace, agent and start line. Work that already exists needs manual steps. The 2026-12-19 playground session showed two of them:

- **P2**: worktrees created outside SpecForge (with plain `git worktree add`, or by an agent) did not appear under their registered project. The project's main checkout even said "No features: no feature folders under specs/." while its worktrees held three features. The maintainer had to run `d` (discover) on the `.worktrees` folder to find them.
- **P5**: on an existing feature, `w` opened a workspace whose first tab was a blank shell, and `A` then added a second tab for the agent. `A` on a feature without a workspace refused with "press w first". No earlier decision required this: 005 FR-007 only covered features that already have a workspace, and 008 only made the refusal visible.

This slice makes existing worktrees visible and registrable from their project, and makes `A` start an agent on any feature in one step.

## Clarifications

### Session 2026-12-20

- Q: Which key registers all of a project's dimmed worktrees at once? → A: Option A. `D` on the project row or on any of its dimmed rows registers all of them after one confirmation; `a` on a dimmed row registers that one (FR-004).
- Q: What does a dimmed worktree row show? → A: Option A. One line with the worktree's name and its feature count. It cannot be expanded, and feature keys such as `w` and `A` do not act on it until it is registered (FR-001a).
- Q: Reword or hide the main checkout's "No features" line when its worktrees hold features? → A: Option A. Reword it to "No features here; N in worktrees below.", where N counts the features of registered and dimmed worktrees (FR-007).
- Q: If `A` opens a workspace but the agent fails to start, keep or close the workspace? → A: Option A. Keep it, report and log the failure; a later `A` reuses the idle first pane (FR-016a). *(Planning note: "reuses" applies when the FR-011 check finds the pane idle and empty; otherwise a new tab is used.)*

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See and register a project's unregistered worktrees (Priority: P1)

Under a registered project, the developer sees the project's Git worktrees that hold Spec Kit features but are not registered yet, as dimmed rows. With `a` the developer registers the worktree under the cursor; with `D`, all of the project's unregistered worktrees. Each registration asks for confirmation first, in a dialog naming the path.

**Why this priority**: This is finding P2. Worktrees made by agents or by plain Git are common, and today they are invisible until the developer guesses that `d` is needed and where to point it.

**Independent Test**: Under a registered project, create two worktrees with plain `git worktree add`, each holding a Spec Kit feature folder. Open the dashboard: both appear dimmed under the project. Register one, then register all, and check that both become normal registered worktrees.

**Acceptance Scenarios**:

1. **Given** a registered project with two Git worktrees created outside SpecForge, each holding at least one Spec Kit feature, **When** the developer opens or refreshes the dashboard, **Then** both worktrees are listed under the project as dimmed, unregistered rows, and nothing has been registered or opened.
2. **Given** the cursor is on one dimmed worktree row, **When** the developer presses `a` and confirms, **Then** that worktree is registered exactly as `a` would register it and shown as a normal row, and the other stays dimmed.
3. **Given** a project has one or more dimmed worktree rows, **When** the developer presses `D` on the project row or one of its dimmed rows and confirms once, **Then** every unregistered worktree of that project is registered, and no dimmed rows remain under it.
4. **Given** the developer is asked to confirm a registration, **When** the developer declines, **Then** nothing is registered and the rows stay dimmed.
5. **Given** a Git worktree of the project holds no Spec Kit feature, **When** the dashboard lists the project, **Then** that worktree is not shown as a dimmed row.

---

### User Story 2 - `A` on a feature without a workspace (Priority: P1)

The developer presses `A` on a feature that has no workspace. After one confirmation, SpecForge opens the feature's workspace and starts the configured agent in its first pane, in one step. No blank shell tab is left behind.

**Why this priority**: This is finding P5. Starting an agent on existing work is the most common way to resume a feature, and today it takes two keys, a refusal and an extra tab.

**Independent Test**: Pick a registered feature with no workspace and an agent configured. Press `A`, confirm once, and check that exactly one workspace exists for the feature, that its first pane runs the agent in the feature's worktree, and that there is no blank shell tab.

**Acceptance Scenarios**:

1. **Given** a feature without a workspace and a configured agent, **When** the developer presses `A` and confirms, **Then** exactly one workspace is opened for the feature, the agent runs in its first pane with the worktree as its folder, and the workspace has no other tab.
2. **Given** the same situation, **When** the developer presses `A` and declines, **Then** no workspace is opened and no agent is started.
3. **Given** `A` starts an agent this way, **When** the agent starts, **Then** nothing is typed into it (the 008 decision: only `n` types the start line).
4. **Given** no agent is configured for the project, **When** the developer presses `A` on a feature without a workspace, **Then** SpecForge refuses as today for a missing agent, and opens no workspace.

---

### User Story 3 - `A` reuses an idle, empty first pane (Priority: P2)

The developer presses `A` on a feature whose workspace already exists and whose first pane is an idle, empty shell (for example, after `w`). SpecForge starts the agent in that pane instead of adding a tab. A second `A` on the same feature adds a tab for a second agent, as today.

**Why this priority**: It removes the leftover blank tab after `w` then `A`. It ranks below the stories above because the result is only a tidier workspace; the agent starts either way.

**Independent Test**: Press `w` on a feature without a workspace, then `A`: the agent runs in the first pane and there is one tab. Press `A` again: a second tab with a second agent appears.

**Acceptance Scenarios**:

1. **Given** a feature's workspace whose first pane is an idle, empty shell, **When** the developer presses `A` and confirms, **Then** the agent starts in that pane and no tab is added.
2. **Given** a feature's workspace whose first pane already runs an agent, **When** the developer presses `A` and confirms, **Then** a new tab is added with a second agent, as today.
3. **Given** a feature's workspace whose first pane is a shell with text typed but not submitted, or a running command, or a state that SpecForge cannot determine, **When** the developer presses `A` and confirms, **Then** a new tab is used, and the first pane is left untouched.

---

### User Story 4 - The main checkout's "No features" line no longer misleads (Priority: P2)

When a project's main checkout has no feature folders but its worktrees listed below do, the dashboard says "No features here; N in worktrees below." instead of "No features" as if the project had none.

**Why this priority**: It removes a false statement that sent the maintainer looking in the wrong place, but the worktree rows of Story 1 already show the truth below it.

**Independent Test**: Use a project whose main checkout has no `specs/` features and whose worktrees (registered or not) hold features. Check that the main checkout's row does not claim the project has no features.

**Acceptance Scenarios**:

1. **Given** a main checkout with no feature folders and at least one worktree, registered or unregistered, that holds features, **When** the dashboard lists the project, **Then** the main checkout's line reads "No features here; N in worktrees below.", with N the distinct own features (see Assumptions) of its registered and dimmed worktrees together.
2. **Given** a main checkout with no feature folders and no worktree holding features, **When** the dashboard lists the project, **Then** the "No features" line is shown as today.

---

### Edge Cases

- A worktree listed by Git no longer exists on disk (prunable): it is not shown as a dimmed row and is never read.
- A worktree is on a detached HEAD or has a bare main repository: it is listed if it holds features; its name follows the same rule as `a`.
- A worktree path is outside the registered project's folder (Git allows this): it is listed and readable because it is in the project's own worktree list; no other folder is read.
- A worktree is registered from another SpecForge tab while it is shown dimmed here: after the 016 refresh, it shows as a normal row.
- `git` is missing or the project is no longer a Git repository: no dimmed rows are shown, and the project is otherwise listed as today, with the Git error shown as today.
- "Register all" while one worktree fails to register (for example it vanished): the others are still registered, and the message names the one that failed.
- `A` while another SpecForge action is running: refused as today (one action at a time).
- `A` on a feature without a workspace, and the workspace opens but the agent fails to start: the workspace stays (FR-016a), the failure is reported and logged, SpecForge does not retry by itself, and a later `A` starts the agent in the first pane if it is found idle and empty, otherwise in a new tab.
- `A` on a feature without a workspace when Herdr is absent: refused as today for workspace actions, with no Herdr process started.
- The first pane's idle state is reported by Herdr but its shell has text typed and not submitted: if SpecForge cannot tell, it treats the pane as not empty and adds a tab.

## Requirements *(mandatory)*

### Functional Requirements

**Unregistered worktrees**

- **FR-001**: For each registered project, SpecForge MUST list the project's Git worktrees that are not registered and hold at least one Spec Kit feature, as dimmed rows under that project.
- **FR-001a**: A dimmed worktree row MUST be one line showing the worktree's name and the number of features it holds. It MUST NOT expand, and feature actions (such as `w`, `A`, `X`) MUST NOT act on it; pressed on it, they MUST say that the worktree must be registered first (`a` or `D`).
- **FR-002**: Finding these worktrees MUST use only Git's read-only worktree list of the registered project, and reading their `.specify` folder and Spec Kit current feature file (`.specify/feature.json`). SpecForge MUST NOT read any folder outside that list, and MUST NOT open, register or change anything while listing.
- **FR-003**: Worktrees that Git reports as missing or prunable MUST NOT be listed and MUST NOT be read.
- **FR-004**: `a` on a dimmed worktree row MUST register that worktree. `D` on a project row or on any of its dimmed worktree rows MUST register all of that project's dimmed worktrees. On every other row, `a` and `D` MUST keep their current behaviour (`D` is unused today).
- **FR-005**: Each registration MUST ask for confirmation, in a dialog naming the worktree path or paths, before it registers anything. "Register all" MUST ask once for the whole set and name how many worktrees it will register.
- **FR-006**: A worktree registered through FR-004 MUST end up in the same registry state as when registered with `a`, and MUST then be shown as a normal registered row.
- **FR-007**: When a main checkout has no feature folders but at least one of the project's worktrees (registered or dimmed) holds features, the main checkout's line MUST read "No features here; N in worktrees below.", where N is the number of distinct own features (see Assumptions) of the project's registered and dimmed linked worktrees together.

**Starting an agent on any feature**

- **FR-008**: `A` on a feature without a workspace MUST, after one confirmation, open the feature's workspace and start the configured agent in its first pane, with the feature's worktree as its folder. It MUST NOT leave a blank shell tab.
- **FR-009**: `A` on a feature whose workspace's first pane is an idle, empty shell MUST start the agent in that pane instead of adding a tab.
- **FR-010**: In every other case, `A` MUST add a new tab for the agent, as today. A second `A` on the same feature MUST add a second agent in a new tab.
- **FR-011**: Whether a pane is an "idle, empty shell" MUST be decided from the adapter's or Herdr's reported state. When that state is missing, unknown, or does not rule out typed text or a running command, SpecForge MUST treat the pane as not empty and use a new tab.
- **FR-012**: `A` MUST start a blank agent, with nothing typed into it, as decided in 008. Only `n` → "Start with agent" types the start line.
- **FR-013**: `A` MUST keep today's refusals when no agent is configured or Herdr is absent, and MUST NOT open a workspace in those cases.

**Shared rules**

- **FR-014**: Every action in this slice (each registration, opening a workspace, starting an agent) MUST use the one-action-at-a-time guard of 006.
- **FR-015**: Every step of these actions MUST be recorded in the workspace action log, as in 005, including declined confirmations and failures.
- **FR-016**: If an action partly succeeds (for example the workspace opens but the agent does not start, or some worktrees of "register all" fail), SpecForge MUST report what happened and what did not, and MUST NOT retry by itself.
- **FR-016a**: If `A` opened a workspace and the agent then failed to start, SpecForge MUST keep the workspace, MUST NOT close it by itself, and MUST say in its message that pressing `A` again starts the agent: in the first pane if it is then found idle and empty (FR-009), otherwise in a new tab (FR-010).

### Key Entities

- **Unregistered worktree**: a Git worktree in a registered project's worktree list that holds at least one Spec Kit feature and has no registry entry. Shown dimmed under its project.
- **Registered worktree**: a worktree with a registry entry, as today.
- **Feature workspace**: the Herdr workspace of a feature (005), whose first pane may be reused by `A`.
- **First pane state**: what the adapter or Herdr reports about the workspace's first pane (idle empty shell, running, unknown), used only to decide between reusing the pane and adding a tab.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: With two worktrees created by plain Git under a registered project, both appear dimmed under it, with no manual discovery step, in 10 of 10 tries.
- **SC-002**: The developer registers one dimmed worktree with one key and one confirmation, and all remaining ones with one key and one confirmation.
- **SC-003**: `A` on a feature without a workspace takes one key and one confirmation and results in exactly one workspace with the agent in its first pane and no blank tab, in 10 of 10 tries.
- **SC-004**: A second `A` on the same feature results in a second tab with a second agent, in 10 of 10 tries.
- **SC-005**: In every test case with typed text, a running command, an agent or an unreadable state in the first pane (quickstart T9), SpecForge starts the agent in a new tab and sends nothing to the first pane. The best-effort limitations listed in Assumptions are limitations, not failures of this criterion.
- **SC-006**: During a test session, listing unregistered worktrees reads no folder outside the registered projects' worktree lists, and registers nothing without confirmation.
- **SC-007**: All existing offline suites and live checks still pass.
- **SC-008**: The maintainer resumes at least one existing feature with `A` and registers at least one externally created worktree from the dashboard during dogfooding, and accepts the slice.

## Assumptions

- A worktree "holds a Spec Kit feature" when its `.specify` folder exists and it has at least one *own feature*: its branch name is a feature folder name, or its Spec Kit current feature (`.specify/feature.json`) names one. Its feature count is the number of its own features. *(Corrected at planning, research R2: feature folders are committed, so every worktree holds the main branch's `specs/` folders; counting them would make every worktree a feature worktree. This is the own-feature test 010 uses for registered worktrees.)*
- The confirmation for `A` on a feature without a workspace names both steps (open the workspace, start the agent) so one confirmation covers both.
- The 016 refresh triggers (`r`, tab shown again, registry change) also refresh the dimmed rows; this slice adds no new refresh trigger.
- Herdr or the adapter can report enough about a pane to recognise an idle, empty shell in common cases. Planning validates this against the installed Herdr version (constitution VII). If it cannot, FR-011 makes `A` always add a tab when a workspace exists, which is still correct.
- Detecting an "idle, empty shell" is best-effort (constitution VI). Expected limitations, stated here so the reviews judge against them (research R5):
  - It may miss an idle shell (an unusual or right-side prompt, or a first tab split into panes) and add a tab instead. This is always safe.
  - Text typed at the prompt that itself ends with a prompt character (for example `echo $`) looks like an empty prompt, so the pane may be reused. This is contrived input.
  - Text typed into the pane in the moment between the check and the agent start (well under a second, while the developer is pressing `A` in the dashboard) is not seen.
  
  Apart from these, a pane with typed text or a running command is never reused.
- Tests use isolated registry and state folders, synthetic projects and worktrees, as in earlier slices.

## Out of Scope

- The styling of the dimmed rows (slice D).
- The help text that explains dimmed rows and the new keys (slice D, `?` page).
- Changing `n` → "Start with agent", or typing a start line on `A`.
- Discovering worktrees of projects that are not registered (that stays with `d`).
- The other refinement slices (A, B, D) from the 2026-12-19 playground.

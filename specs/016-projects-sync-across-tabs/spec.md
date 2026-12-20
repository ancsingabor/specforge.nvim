# Feature Specification: Projects Stay in Sync Across Tabs

**Feature Branch**: `016-projects-sync-across-tabs`

**Created**: 2026-12-20

**Status**: Draft

**Input**: User description: "Projects stay in sync across SpecForge tabs (refinement after the 2026-12-19 playground; findings P14, P13).

Context: since 014 the Herdr plugin opens one SpecForge tab per project, each running its own
Neovim, and the maintainer decided on 2026-12-19 to keep it that way. Only one of those Neovims
runs the judge (judgelock). In the playground session, a worktree registered in one tab
(002-weekly-report) stayed unknown in another: its agent showed as \"feature unknown\", it was
counted in \"1 outside registered projects\", the judge never ran for it, and sf-pomo's auto mode
never applied. Cause (code reading): a dashboard re-reads the registry only when it opens and
after its own actions; `r` does not, and other Neovims never hear of the change. Separately, a
tab left in the background overnight showed yesterday's \"observed\" times and out-of-date agent
counts when shown again.

User stories:
- P1: When I register or remove a project or worktree in any SpecForge tab, every other tab and
  the judge see the change within a few seconds, with no restart.
- P1: When I come back to a SpecForge tab that was in the background, it shows current project
  data and agent states, or marks clearly what is old.
- P2: `r` always re-reads everything: the registry, the projects and Herdr's state.

Requirements:
- The registry is re-read on `r`, when a SpecForge buffer or tab is shown again, and when the
  registry folder changes (a file watcher, debounced). The judge works on the same, current
  list.
- Project reads and the Herdr snapshot are refreshed when a tab is shown again. If a refresh
  fails or is still pending, the age is shown (for example \"observed 17 h ago\" in a warning
  style) instead of an absolute time that looks current.
- If agent counts stay wrong after `r`, the cause is found and fixed: it would mean the live
  Herdr subscription of a background Neovim is broken.
- No extra subprocesses while Herdr is absent (001/005 rules). Reads stay read-only.

Acceptance:
- Register a worktree in tab 1; within 5 s tab 2 lists it, its agent maps to its feature, and
  the judge applies that project's mode.
- Remove a project in tab 2; tab 1 drops it without a restart.
- Leave a tab in the background, change agent states and files, show the tab again: current
  data, or a visible age marker.

Out of scope: one shared tab for all projects (rejected on 2026-12-19); the UI styling of the
marker (slice D picks the colour; this slice names the highlight group)."

## Context

Since slice 014, SpecForge's Herdr plugin opens one SpecForge tab per project. Each tab runs its own Neovim. The maintainer decided on 2026-12-19 to keep this design. For each project, only one of these Neovims runs the judge, under the judge lock added in 014.

All Neovims share one **registry** of projects and worktrees on disk. Today each dashboard reads it only when it opens and after its own register or remove actions. Pressing `r` does not re-read it, and other Neovims are never told that it changed.

The 2026-12-19 playground session showed the effect (findings P14, P13):

- **P14**: the worktree `002-weekly-report` was registered in one tab and stayed unknown in another. Its agent showed as "feature unknown" and was counted in "1 outside registered projects". The judge never ran for it, so sf-pomo's auto mode never applied.
- **P13**: a tab left in the background overnight, when shown again, showed yesterday's "observed" times as if they were current, and agent counts that no longer matched Herdr.

This slice keeps every Neovim's view of the registry, the projects and the agents current, and marks data that could not be refreshed with its age.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Registry changes reach every tab and the judge (Priority: P1)

The developer registers a project or a feature worktree in one SpecForge tab, or removes one. Within a few seconds, every other open SpecForge tab shows the change, and the judge treats agents in the new project or worktree according to that project's mode. No tab needs a restart.

**Why this priority**: This is finding P14. Without it, agents in a newly registered worktree are unmapped and unjudged, and auto mode silently does nothing.

**Independent Test**: With two SpecForge tabs open for two projects, register a feature worktree in tab 1 and check, without touching tab 2, that tab 2 lists it within 5 seconds, maps its agent to the feature, and that the judging Neovim applies the project's mode to it.

**Acceptance Scenarios**:

1. **Given** two SpecForge tabs are open and an agent runs in a feature worktree that is not registered, **When** the developer registers that worktree in tab 1, **Then** within 5 seconds tab 2 lists the worktree, the agent is shown under its feature (not as "feature unknown" and not counted as outside registered projects), and the judge applies that project's mode to the agent's next turn.
2. **Given** the Neovim that holds the judge lock for a project is not the one where the worktree was registered, **When** the worktree is registered, **Then** that judging Neovim uses the new worktree within 5 seconds, without a restart.
3. **Given** two SpecForge tabs are open and both list a project, **When** the developer removes the project in tab 2, **Then** tab 1 no longer lists it within 5 seconds, without a restart, and the judge stops judging its agents.
4. **Given** several registry changes happen within one second (for example a register followed by a feature tag), **When** the other tabs update, **Then** each tab re-reads the registry once for the burst, not once per change, and ends with the final state.

---

### User Story 2 - A tab shown again is current, or says how old it is (Priority: P1)

The developer comes back to a SpecForge tab that has been in the background, for minutes or overnight. It shows current project data and agent states. Any data it could not refresh yet is marked with its age, so it never looks current when it is not.

**Why this priority**: This is finding P13. Old times shown as current mislead the developer about what agents are doing.

**Independent Test**: Leave a SpecForge tab in the background, change agent states and project files from elsewhere, then show the tab again. Check that it shows the new data, or that each part it could not refresh shows its age in the stale style.

**Acceptance Scenarios**:

1. **Given** a SpecForge tab has been in the background while agent states, project files and the registry changed, **When** the developer shows the tab again, **Then** the tab re-reads the registry, the projects and Herdr's state, and shows the current data.
2. **Given** a tab is shown again and a refresh fails or has not finished, **When** the dashboard draws that data, **Then** it shows the data's age (for example "observed 17 h ago") in the stale style instead of an absolute time that looks current.
3. **Given** a pending refresh then finishes, **When** the dashboard redraws, **Then** the age marker is replaced by the normal display.
4. **Given** Herdr is not running, **When** a tab is shown again, **Then** no Herdr process is started for the refresh, and the dashboard shows Herdr's state as not observed, as today.

---

### User Story 3 - `r` re-reads everything (Priority: P2)

The developer presses `r` in a SpecForge dashboard. It re-reads the registry, every listed project, and Herdr's state, and redraws. After `r`, the agent counts match Herdr.

**Why this priority**: `r` is the developer's manual way out when anything looks wrong. Stories 1 and 2 make it rarely needed, so it ranks below them.

**Independent Test**: Change the registry from another tab while the file watching of Story 1 is disabled or has not yet fired, press `r`, and check that the change appears. Change agent states, press `r`, and check that the counts match Herdr.

**Acceptance Scenarios**:

1. **Given** the registry changed and this tab has not yet seen the change, **When** the developer presses `r`, **Then** the dashboard shows the current registry.
2. **Given** agent states changed in Herdr, **When** the developer presses `r`, **Then** the agent counts and states shown match Herdr's state at that moment.
3. **Given** the live Herdr updates of a background Neovim stopped arriving, **When** the developer presses `r`, **Then** the counts are correct after `r`, and live updates resume.

---

### Edge Cases

- The registry folder does not exist yet when a Neovim starts: the Neovim still notices when the first project is registered, at the latest on the next `r` or when the tab is shown again.
- A registry file is half written when another Neovim reads it: the reader keeps its last good list for that record and picks up the complete file on the next change.
- A registry record is invalid: it is skipped as today, and the other records are still used.
- A project is removed while one of its agents is being judged: the judge finishes or abandons that one decision as today's policy says, and judges no further turns of that project.
- The registry changes many times in quick succession: each Neovim re-reads it at most once per debounce window and ends with the final state.
- The tab is shown again while a refresh from an earlier event is still running: no second refresh of the same kind is started; the dashboard shows the result when it arrives.
- The computer slept for hours: the age marker counts real elapsed time, so "observed 17 h ago" is correct after sleep.
- File watching is not available on the system or fails: refreshes still happen on `r` and when a tab is shown again, and the failure is logged once.
- Herdr starts while a tab is in the background: showing the tab again picks up Herdr's state as today's Herdr detection allows.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every SpecForge Neovim MUST re-read the registry (a) when the developer presses `r`, (b) when a SpecForge dashboard buffer or tab is shown again, and (c) when the registry folder changes on disk.
- **FR-002**: Re-reads caused by registry folder changes MUST be debounced: a burst of changes within one second MUST cause one re-read per Neovim, which sees the final state.
- **FR-003**: After a registry change made in any Neovim, every other open SpecForge dashboard MUST show the change within 5 seconds, without a restart or any action by the developer.
- **FR-004**: The judge MUST use the same, current registry as the dashboard of its Neovim. Within 5 seconds of a project or worktree being registered, the Neovim that judges that project MUST map the worktree's agents to their feature and apply the project's mode. Within 5 seconds of a project being removed, it MUST stop judging that project's agents.
- **FR-005**: When a SpecForge dashboard buffer or tab is shown again, the Neovim MUST refresh the project reads and Herdr's state, in addition to the registry.
- **FR-006**: Pressing `r` MUST re-read the registry, every listed project, and Herdr's state, then redraw.
- **FR-007**: Whenever a dashboard shows data whose refresh failed or is still pending, it MUST show that data's age relative to now (for example "observed 17 h ago") instead of an absolute time, using the highlight group `SpecForgeStale`. When the refresh succeeds, the normal display MUST return.
- **FR-008**: `SpecForgeStale` MUST be defined with a default link to a warning style, and the developer or a colour scheme MUST be able to override it, like SpecForge's other highlight groups.
- **FR-009**: If, after `r`, the agent counts or states of a background Neovim still differ from Herdr's state, planning MUST find the cause (for example a broken live Herdr subscription) and the slice MUST fix it, so that after `r` the counts match Herdr and live updates resume.
- **FR-010**: Refreshes MUST start no Herdr subprocess and make no Herdr connection attempt beyond today's detection while Herdr is absent, as the 001 and 005 rules require.
- **FR-011**: Every read added by this slice MUST be read-only: the registry, project folders and Herdr's state are read, never written, by a refresh.
- **FR-012**: Two refreshes of the same kind MUST NOT run at once in one Neovim; a refresh asked for while one is running MUST be covered by the running one or run once after it.
- **FR-013**: If watching the registry folder cannot be set up or fails, the Neovim MUST log the failure once and keep refreshing on `r` and when a tab is shown again.

### Key Entities

- **Registry**: the shared on-disk list of registered projects and their worktrees, one record per entry, used by every SpecForge Neovim.
- **Registry view**: one Neovim's in-memory copy of the registry, used by its dashboard and its judge. This slice keeps it current.
- **Refresh trigger**: an event that causes a re-read: `r`, a dashboard buffer or tab shown again, or a change in the registry folder.
- **Data age**: the time since a piece of shown data (a project read, the Herdr snapshot) was last read successfully. It is shown when a refresh failed or is pending.
- **Stale marker**: the age text drawn with the `SpecForgeStale` highlight group.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In 10 of 10 tries, a worktree registered in one tab appears in a second tab within 5 seconds, with its agent mapped to its feature.
- **SC-002**: In 10 of 10 tries, the judging Neovim applies a newly registered project's mode to its agent's next turn, without a restart.
- **SC-003**: In 10 of 10 tries, a project removed in one tab disappears from another within 5 seconds.
- **SC-004**: After a tab has been in the background for at least one hour, showing it again never shows an absolute "observed" time older than the last successful read without the stale marker.
- **SC-005**: After `r`, the dashboard's agent counts match Herdr's state in 10 of 10 tries, including in a Neovim that was in the background.
- **SC-006**: With Herdr absent, no Herdr subprocess is started by any refresh during a test session.
- **SC-007**: The maintainer uses two or more SpecForge tabs across one working session (dogfooding), including one tab left in the background, and accepts the slice.

## Assumptions

- The one-tab-per-project design of 014 stays; one shared tab for all projects is out of scope (rejected on 2026-12-19).
- The registry stays a folder of per-entry files that each Neovim reads; this slice adds no new shared process or service between Neovims.
- Neovim can watch a folder for changes on the supported platforms (macOS, Linux). Planning confirms this and the behaviour when it is unavailable (FR-013).
- "Shown again" means a SpecForge dashboard buffer becomes visible in a window or its tab becomes the current tab, including when the Herdr tab containing that Neovim is brought to the front and Neovim gains focus. Planning records which editor events cover these cases.
- The debounce window is about one second, short enough to meet the 5-second target in FR-003.
- The judge lock of 014 stays as it is; only the registry view the judge uses changes.
- The colour of `SpecForgeStale` is chosen in slice D; this slice only names the group and gives it a warning-style default link.
- Tests use isolated registry and state folders and synthetic projects, as in earlier slices.

## Out of Scope

- One shared SpecForge tab or Neovim for all projects.
- The final colour and styling of the stale marker (slice D).
- The other refinement slices (B, C, D) from the 2026-12-19 playground.
- Changing the registry's on-disk format.

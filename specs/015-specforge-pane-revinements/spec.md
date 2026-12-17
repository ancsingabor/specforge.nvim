# Feature Specification: Find the Project from the Focused Pane's Folder

**Feature Branch**: `015-specforge-pane-revinements`

**Created**: 2026-12-17

**Status**: Draft

**Input**: User description: "SpecForge's herdr plugin action (specforge.open, bound to prefix+f) should find the project from the folder the user is actually working in, not only from the folder the herdr workspace was created in. [...] Acceptance scenarios: 1. Workspace in ~/Munka (not Git), new tab, cd ~/Munka/specforge, prefix+f: the SpecForge tab for specforge opens or is brought to the front. 2. Workspace created in ~/Munka/specforge, pane cd'd elsewhere: same result as today (the workspace's folder wins). 3. Workspace in ~/Munka, pane in ~ (neither is Git): no tab opens, a clear message is shown, and the log says why. 4. Pane inside a linked worktree of a registered project: the root is the main checkout, as today. Out of scope: changing how herdr reports workspace folders; key bindings."

## Context

Slice 014 added SpecForge's Herdr TUI plugin. Its "Open SpecForge" action (`prefix+f`) finds the project only from the **workspace folder** that Herdr passes to the action (`workspace_cwd`).

A common workflow breaks this. The developer keeps a general workspace, for example `~/Munka`, which is not a Git repository. They open a tab there and `cd` into a project such as `~/Munka/specforge`. Pressing `prefix+f` then stops with "SpecForge needs a workspace in a Git repository", although the focused pane is inside a registered SpecForge project. The plugin log shows this stop. The developer never sees the message, so from their side nothing happens.

**Corrected at planning** (research R1, R2): in Herdr 0.9.5, `workspace_cwd` is not fixed when the workspace is created. Herdr fills it with the focused pane's folder as Herdr last recorded it, and falls back to the workspace's own folder only when that is unknown. `focused_pane_cwd` carries the same recorded value. Herdr prefers a folder the shell reported itself (OSC 7) over the folder the process is really in, so a single old report keeps both fields at `~/Munka` after the developer `cd`s away. This was reproduced live. The failing session itself could not be reconstructed, but this is the one Herdr behaviour found that matches its log. Only the pane's **foreground folder**, which Herdr reads from the running process, follows the `cd`. So this slice falls back to the focused pane's foreground folder, not to `focused_pane_cwd` alone.

This slice refines 014. It amends 014's FR-009 (the stop when the workspace's folder is not in Git) and FR-010 (the plugin reads only the focused workspace's folder). Everything else in 014 stays as it is.

## Clarifications

### Session 2026-12-17

- Q: When `prefix+f` can't open SpecForge and herdr's notification may not show, how should the message appear? → A: A herdr notification and a small popup pane with the message, which closes on any key.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open SpecForge from a project folder inside a general workspace (Priority: P1)

A developer works in a general Herdr workspace whose folder is not a Git repository. In one of its panes they have changed into a project's folder. They press `prefix+f`. SpecForge finds the project from the focused pane's current folder and shows that project's SpecForge tab, exactly as if the key had been pressed in the project's own workspace.

**Why this priority**: This is the reported failure. Without it, the key does nothing in a common workflow.

**Independent Test**: In an isolated Herdr TUI session with the plugin linked, create a workspace in a non-Git folder, change a pane's folder into a registered project and press the key. Check that the project's SpecForge tab opens, or is shown if it already exists.

**Acceptance Scenarios**:

1. **Given** the workspace's folder is `~/Munka` (not in Git) and the focused pane's folder is `~/Munka/specforge` (a registered project), **When** the developer presses `prefix+f`, **Then** the SpecForge tab for `specforge` opens in that project's main-checkout workspace, or is brought to the front if it is already open.
2. **Given** the same setup, and the project has no Herdr workspace for its main checkout yet, **When** the developer presses the key, **Then** that workspace is created and the SpecForge tab opens in it, as in 014.
3. **Given** the focused pane's folder is inside a linked worktree of a registered project, and the workspace's folder is not in Git, **When** the developer presses the key, **Then** the project root is the main checkout, as in 014, and the main checkout's SpecForge tab is shown.
4. **Given** the workspace's folder is not in Git and the focused pane's folder is in a Git repository that is not registered, **When** the developer presses the key, **Then** a SpecForge tab opens in the focused workspace, starting in the focused pane's repository, and the dashboard says that the folder is not a registered project and how to register it. No workspace is created or focused.
5. **Given** the project's SpecForge tab is already open, **When** the developer presses the key twice quickly from a pane in the general workspace, **Then** only one SpecForge tab exists for the project afterwards.

---

### User Story 2 - Existing workspaces behave as before (Priority: P1)

A developer whose workspace was created in a project's folder presses the key, wherever the focused pane has moved. SpecForge behaves exactly as in 014.

**Why this priority**: The change must not alter the behaviour developers already rely on.

**Independent Test**: In an isolated session, create a workspace in a registered project whose workspace folder stays in that project (through a worktree record, or a recorded folder that did not follow the pane), move the focused pane into another Git repository and press the key. Check that the result is the workspace project's SpecForge tab, as in 014.

**Acceptance Scenarios**:

1. **Given** a press for which 014 found a project root from the workspace folder, **When** the developer presses the key, **Then** the result is the same as in 014, whatever the focused pane's foreground folder is.
2. **Given** the workspace folder is in one Git repository and the focused pane's foreground folder is in another, **When** the developer presses the key, **Then** the workspace folder's repository is used.
3. **Given** the workspace is a feature worktree workspace of a registered project, **When** the developer presses the key, **Then** the main checkout's SpecForge tab is shown, as in 014.

---

### User Story 3 - A visible message when there is no project to open (Priority: P2)

A developer presses the key where neither the workspace's folder nor the focused pane's folder is in a Git repository. Nothing opens, and the developer sees a message that says what to do, even when Herdr's notifications are not visible on their screen.

**Why this priority**: Today this case looks like a broken key. A message turns it into a clear instruction. It ranks below Stories 1 and 2 because it opens nothing.

**Independent Test**: In an isolated session, create a workspace in a non-Git folder, leave the focused pane in a non-Git folder and press the key. Check that no tab or workspace is opened, that the message is visible in the Herdr TUI and that the plugin log gives the reason.

**Acceptance Scenarios**:

1. **Given** the workspace's folder is `~/Munka` and the focused pane's folder is `~` (neither in Git), **When** the developer presses the key, **Then** no tab or workspace opens, a herdr notification is sent, and a small popup shows a message such as "Open SpecForge from a folder inside a Git repository".
2. **Given** the same case, **When** the maintainer reads the plugin log, **Then** one line says that neither the workspace's folder nor the focused pane's folder is in a Git repository.
3. **Given** Herdr's notifications do not appear on the developer's screen, **When** the plugin stops with a message, **Then** the developer still sees the message in the popup without opening the log.
4. **Given** the message popup is shown, **When** the developer presses any key, **Then** the popup closes, and the tabs and panes are as they were before the key press.

---

### User Story 4 - The log says where the project came from (Priority: P3)

A maintainer debugging a key press reads the plugin log and sees whether the project root came from the workspace's folder or from the focused pane's folder.

**Why this priority**: It makes problems like the one in this slice easy to diagnose, but changes nothing the developer sees.

**Independent Test**: Run scenarios from Stories 1 and 2 and check that each log line for the found root names its source.

**Acceptance Scenarios**:

1. **Given** the root came from the workspace's folder, **When** the maintainer reads the log, **Then** the line naming the root says its source is the workspace.
2. **Given** the root came from the focused pane's folder, **When** the maintainer reads the log, **Then** the line naming the root says its source is the focused pane.

---

### Edge Cases

- Herdr reports no folder for the focused pane, in either form: SpecForge uses only the workspace's folder, as in 014. If that folder is not in Git, Story 3 applies.
- Herdr reports no workspace folder, but the focused pane's folder is in Git: the focused pane's folder gives the root. A focused workspace is still required. Without one, the plugin stops with a visible message.
- The focused pane's folder no longer exists, or cannot be resolved: it is treated as not in a Git repository.
- The focused pane's folder is a symbolic link into a project: it is resolved to its real path before Git is asked.
- The focused pane is the SpecForge pane itself: its folder is the project root, so the key keeps the current tab shown, as in 014.
- The workspace's folder is in Git only through Herdr's worktree provenance (Herdr reports the repository root): this counts as the workspace's folder being in Git, and the workspace wins.
- The focused pane's folder is in a repository whose main checkout folder is missing: a visible message says so and nothing changes, as in 014.
- The focused pane's folder is inside a Git repository nested in another (a submodule or a nested clone): the repository Git reports for that folder is used, as for a workspace folder in 014.
- A second key press while the first is still running: the double-press lock from 014 applies unchanged.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The action MUST find the project root from the focused workspace's folder first, as in 014: Herdr's worktree record for the workspace, then the workspace folder Herdr passes to the action. If neither gives a root because it is missing or not in a Git repository, the action MUST try the focused pane's current folder: first its foreground folder, which Herdr reads from the pane's running process, then the pane folder Herdr passes to the action.
- **FR-002**: When the workspace folder (as defined in Key Entities) is in a Git repository, it MUST decide the project root, whatever the focused pane's foreground folder is. Every key press for which 014 found a root MUST therefore give the same result as in 014.
- **FR-003**: A root found from the focused pane's folder MUST be handled exactly like one found from the workspace's folder: a linked worktree resolves to its main checkout; a registered project goes to its main checkout's workspace, created if missing; an existing SpecForge tab is reused; and the double-press lock is kept.
- **FR-004**: For an unregistered repository found from the focused pane's folder, the action MUST open the SpecForge tab in the focused workspace, starting in that repository, so the dashboard reports the right folder. It MUST NOT create a workspace for that repository or go to one.
- **FR-005**: Both folders MUST be treated as untrusted input: each MUST be resolved to its real path before use, and Git MUST be run on it read-only. Apart from these folders, the action MUST read only what 014 already reads: the project root it finds, folders inside that root, and SpecForge's registry.
- **FR-006**: When neither folder gives a root, the action MUST open no tab and change no workspace, and MUST show a message that says what to do, such as "Open SpecForge from a folder inside a Git repository".
- **FR-007**: Every message the action stops with MUST be shown twice: as a herdr notification, as today, and in a small popup over the Herdr screen that shows the message and closes when the developer presses any key. The popup MUST NOT open a tab or pane, change focus to another workspace, or leave anything behind once closed. Planning MUST check how notifications appear in Herdr 0.9.5 and record the result.
- **FR-008**: The plugin log line that names the project root MUST also name its source: the workspace or the focused pane. When neither folder gives a root, the log MUST say so.
- **FR-009**: The plugin README MUST say that the key finds the project from the workspace folder, or, when that is not in a Git repository, from the folder of the focused pane, and that the workspace folder wins when both are in Git.

### Key Entities

- **Workspace folder**: the folder of the focused workspace, as Herdr passes it to the action: the workspace's worktree record if it has one, then `workspace_cwd`. In Herdr 0.9.5, `workspace_cwd` is the focused pane's recorded folder (which can be stale), falling back to the folder the workspace was created in when the pane has none (research R1).
- **Focused pane folder**: the current folder of the pane that had focus when the key was pressed. Herdr knows it in two forms: the folder it last recorded for the pane (which can be stale), and the foreground folder it reads from the pane's running process (which follows `cd`).
- **Message popup**: a short-lived Herdr popup over the whole screen (not a pane, and in no workspace) that shows one stop message and closes on any key.
- **Root source**: which of the two folders gave the project root. It is recorded in the plugin log.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In a general (non-Git) workspace with a pane inside a registered project, one key press shows that project's SpecForge tab in 10 of 10 tries.
- **SC-002**: For workspaces created in a project's folder, the four 014 acceptance checks (main checkout, feature worktree, unregistered repository, existing tab) give the same result as before this slice, whatever the focused pane's folder is.
- **SC-003**: In every case where the action opens nothing, the message popup appears within 2 seconds of the key press, and one key press closes it, leaving the tabs and panes as they were.
- **SC-004**: For every key press, the plugin log tells whether the root came from the workspace's folder or the focused pane's folder, or that neither gave one.
- **SC-005**: The maintainer uses the key from a general workspace in one working session (dogfooding) and accepts the slice.

## Assumptions

- Herdr 0.9.5 passes the focused pane's ID and recorded folder to plugin actions, and its snapshot gives each pane's foreground folder. Planning checked both live (research R1, R2): the recorded folder can be stale, and the foreground folder follows `cd`.
- The focused pane's folder is a folder the developer chose by working there, like the workspace's folder. Reading it stays within Constitution V's user-approved directories.
- The current stop message, "SpecForge needs a workspace in a Git repository", is replaced by the new wording. Other stop messages (missing Neovim, missing main checkout, Herdr refusals) keep their wording but become visible under FR-007.
- Herdr 0.9.5's plugin interface can open a plugin-owned pane as a popup (recorded in 014's research). Planning confirms this placement for the message popup. If a stop happens before Neovim is found, the popup must not need Neovim.
- Tests run against an isolated Herdr TUI session, as in 014 FR-013.

## Out of Scope

- Changing how Herdr reports workspace or pane folders.
- Key bindings, including the default `prefix+f`.
- Choosing among other panes of the workspace (for example, the most recent pane in a Git repository). Only the focused pane's folder is used.
- Any change to the SpecForge dashboard, the 012 mod or SpecForge's Neovim core.

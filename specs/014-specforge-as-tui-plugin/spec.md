# Feature Specification: SpecForge as a Herdr TUI Plugin

**Feature Branch**: `014-specforge-as-tui-plugin`

**Created**: 2026-12-15

**Status**: Draft

**Input**: User description: "It seems there are herdr TUI plugins existing. If specforge feasible for that, let's create a plugin too. We already have App mod, so that should stay - let's specify how can we also use the plugin possibility."

## Context

SpecForge works with two Herdr front ends:

- **The Herdr TUI** (the terminal app, 0.9.5 on the maintainer's machine). SpecForge 004–010 use its socket API. This is the full integration: agent view, inbox, answering, the judge and feature workspaces.
- **The Herdr app** (a desktop window over herdr-core). Slice 012 added a SpecForge **mod** for it (`herdr-app/`). The mod opens SpecForge's Neovim dashboard in a pane, and the dashboard shows Herdr-app agents read-only.

The Herdr TUI has its own extension mechanism: **plugins**. Feasibility was checked when this spec was written. The installed Herdr 0.9.5 has `herdr plugin install | link | update | uninstall | list | action | pane`. A plugin is a folder with a `herdr-plugin.toml` manifest. The manifest declares commands that Herdr launches: actions, key bindings, event hooks and plugin-owned terminal panes, each placed as an overlay, popup, split, tab or zoomed pane. A public GitHub repository with the topic `herdr-plugin` and a valid manifest is listed in Herdr's plugin marketplace automatically, with no review step. Herdr calls this "plugin v1, an early interface". Its only UI is terminal panes, so a plugin cannot draw native panels.

Today a TUI user must open a Herdr pane, start Neovim in the right folder and run `:SpecForge` by hand. This slice packages that as a plugin: one key in the Herdr TUI opens SpecForge's Neovim dashboard for the focused workspace's project. The plugin is the TUI counterpart of 012's mod. The mod stays as it is.

## Clarifications

### Session 2026-12-15

- Q: When you press the SpecForge key in the Herdr TUI, how should the dashboard appear? → A: In its own tab in the workspace. The key opens the tab, or switches to it if it is already open. Leaving the tab keeps Neovim running.
- Q: With one SpecForge tab per workspace, five feature workspaces would mean five Neovim sessions running the same dashboard. Should there instead be one SpecForge tab per project, reached from any of that project's workspaces? → A: One tab per project. It lives in the project's main-checkout workspace. Pressing the key in any of the project's worktree workspaces switches there, and opens the tab (and the workspace, if needed) when there is none yet.
- Q: Which key should open the SpecForge tab by default in the Herdr TUI? → A: prefix+f (Ctrl+B, then F, with Herdr's default prefix).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open SpecForge from the Herdr TUI with one key (Priority: P1)

A developer working in the Herdr TUI presses the SpecForge key, or runs the plugin's "Open SpecForge" action. Herdr switches to the project's SpecForge tab, which runs SpecForge's own Neovim dashboard for the project of the focused workspace. A project here is a checkout registered in SpecForge, together with its worktrees. There is one SpecForge tab per project, in the workspace of the project's main checkout, and it shows all of the project's worktrees (010). If the tab does not exist yet, the key opens it, and also opens the main checkout's workspace if needed. The developer leaves it like any other tab, and Neovim keeps running there. Because this is the full TUI integration, everything the dashboard does today works in the tab: the agent view, the inbox, answering, the judge and starting or closing feature workspaces.

**Why this priority**: This is the plugin's whole value: SpecForge is one key away in the tool where the agents run.

**Independent Test**: In an isolated Herdr TUI session with the plugin linked, focus a workspace inside a registered Spec Kit project. Press the key and check that the SpecForge tab shows that project's dashboard. Use one existing action, for example opening a spec, and check that it works.

**Acceptance Scenarios**:

1. **Given** the focused workspace's folder is inside a registered Spec Kit project, **When** the developer opens SpecForge, **Then** the SpecForge tab shows that project's features, phases and agents, as the Neovim dashboard does.
2. **Given** the focused workspace's folder is a worktree of a registered project, **When** SpecForge is opened, **Then** Herdr switches to the SpecForge tab in the main checkout's workspace, opening that workspace and tab if needed, and the tab shows the project with the worktree as in 010.
3. **Given** the focused workspace's folder is in a Git repository that is not registered in SpecForge, **When** SpecForge is opened, **Then** a SpecForge tab opens in the focused workspace, and the dashboard says that the folder is not a registered Spec Kit project and how to register it. No workspace is created.
4. **Given** SpecForge is open, **When** the developer switches to another tab or workspace, **Then** the other tabs and panes are as they were, and SpecForge keeps running in its tab.
5. **Given** the project's SpecForge tab is open but not shown, **When** the developer presses the key in any workspace of the same project, **Then** Herdr switches to that tab and the same Neovim session is there, with its buffers and cursor. No second SpecForge tab is opened for the project.
6. **Given** SpecForge is open for one project, **When** the developer presses the key in a workspace of another registered project, **Then** that project's own SpecForge tab opens or is shown, and the first project's tab is unchanged when the developer switches back.
7. **Given** the developer starts a feature with an agent (`n`) or answers an inbox item from the SpecForge tab, **When** the action finishes, **Then** it behaves exactly as from a Neovim session started by hand, with the same confirmations and audit record.

---

### User Story 2 - Install, update and remove the plugin with Herdr's own commands (Priority: P1)

A developer installs SpecForge's plugin with Herdr's plugin command (`herdr plugin install` with SpecForge's repository and plugin folder). Before anything is installed, Herdr's preview shows what the plugin runs. `herdr plugin update` upgrades it in place, and `herdr plugin uninstall` removes it. A contributor working on SpecForge links the plugin from their checkout instead.

**Why this priority**: Without a working install there is nothing to use or list.

**Independent Test**: Under an isolated home, link the plugin from a checkout. Check that Herdr lists it with no manifest warnings, that its action exists and its key block applies, and that unlinking leaves Herdr's plugin list and key bindings as they were before. `herdr plugin install` accepts only GitHub sources (research R8), so the GitHub install, update and uninstall are checked at dogfooding.

**Acceptance Scenarios**:

1. **Given** the plugin is not installed, **When** the developer installs it, **Then** Herdr lists it as enabled, with SpecForge's name and version and no warnings.
2. **Given** a key the plugin would use is already bound in the developer's Herdr configuration, **When** the plugin is installed, **Then** the developer's binding wins, and the plugin's README says how to bind the action to another key.
3. **Given** a prerequisite is missing (Neovim, or SpecForge in that Neovim), **When** the developer opens SpecForge, **Then** the SpecForge tab says which one is missing and how to get it, instead of an empty or broken tab.
4. **Given** the plugin is installed, **When** the developer updates or uninstalls it with Herdr's commands, **Then** it is upgraded in place or removed, and nothing outside the plugin's own files is changed or left behind.
5. **Given** the Herdr TUI is older than the version the plugin needs, **When** the developer installs it, **Then** Herdr refuses it with the minimum version stated in the manifest.

---

### User Story 3 - Listed in Herdr's plugin marketplace (Priority: P2)

A developer browsing Herdr's plugin marketplace finds SpecForge with a short description and can install it from there. The same repository stays listed in the app gallery as a mod (012).

**Why this priority**: Being findable is part of the maintainer's goal, but it depends on the public repository, which already exists (`ancsingabor/specforge.nvim`, published 2026-12-14).

**Independent Test**: Check the repository against the marketplace's listing requirements (as found in planning) with a checklist. After the merge, confirm that the marketplace shows SpecForge's plugin with the manifest's name and version.

**Acceptance Scenarios**:

1. **Given** the repository is prepared, **When** the listing checklist is run, **Then** every requirement is met: the topic, a valid manifest on the default branch and its required metadata.
2. **Given** the plugin is added to the repository, **When** the gallery and marketplace are checked, **Then** the 012 mod is still listed and still installs as before.
3. **Given** the slice is not yet accepted, **When** its work is in progress, **Then** nothing is pushed to the public repository's default branch, and no topic is added before the maintainer accepts the slice.

---

### Edge Cases

- No workspace is focused, or the focused workspace's folder is not in a Git repository: a Herdr notification says that SpecForge needs a workspace in a Git repository. No tab or workspace is opened.
- Herdr runs as a remote session (`herdr --remote`): plugins run where the Herdr server runs, so SpecForge would run on that machine. The plugin cannot detect this (research R9). Remote sessions are not checked in this slice, and the README says so.
- SpecForge's Neovim exits (`:q`) inside the SpecForge tab: the tab closes. The next key press opens a new tab with a fresh session, with no error.
- The developer closes the SpecForge tab with Herdr's own close command: the next key press opens a new tab with a fresh session.
- Herdr restarts and restores the session: the SpecForge tab comes back labelled `SpecForge`, but its Neovim is gone, and Herdr no longer treats the pane as the plugin's own (research R12). The next key press replaces that leftover tab with a fresh SpecForge tab, so the project still has one SpecForge tab.
- The main checkout's workspace was closed while its SpecForge tab was open: the tab closed with it, and the next key press reopens the workspace and a fresh SpecForge tab.
- The project's main checkout folder is missing (010's missing-worktree case): the key says so and changes nothing.
- The developer already runs SpecForge in a Neovim they started by hand in the same project: both work, with the same one-action-at-a-time rule as two hand-started sessions today.
- The user's Neovim configuration is slow to start, or uses the network (a plugin manager): the SpecForge tab shows Neovim as it starts and does not report SpecForge as missing too early.
- Both the Herdr TUI and the Herdr app are installed: the plugin changes nothing in the app's setup, and the mod changes nothing in the TUI's.
- Plugins run with the user's full rights, and Herdr does not sandbox or review them: the README says exactly what the plugin runs.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The repository MUST contain a Herdr TUI plugin in its own top-level folder, apart from SpecForge's Neovim core and the 012 mod's `herdr-app/` folder, so that the core depends on neither.
- **FR-002**: The plugin MUST be installable, linkable, updatable and removable with Herdr's own plugin commands alone. It MUST NOT need an installer of its own and MUST NOT edit the developer's Herdr configuration files.
- **FR-003**: The plugin's manifest MUST state the lowest Herdr TUI version it was checked against, and the platforms it supports.
- **FR-004**: The plugin MUST offer one action, "Open SpecForge", and document the default key `prefix+f` for it. Herdr 0.9.5 plugins cannot ship key bindings (research R5), so the README MUST give the block that binds it in the developer's Herdr configuration. The action shows the SpecForge tab of the focused workspace's project. That tab runs SpecForge's Neovim dashboard for the project and lives in the workspace of the project's main checkout. If the tab does not exist, the action opens it, and opens the main checkout's workspace first if Herdr has none.
- **FR-005**: Each registered project MUST have at most one working SpecForge tab, whichever of its workspaces the key is pressed in. The key MUST act on the tab of the focused workspace's project. Leaving the tab and coming back to it, with the key or with Herdr's own tab switching, MUST show the same Neovim session while Herdr keeps running.
- **FR-006**: The plugin MUST be a launcher only. It MUST NOT draw SpecForge's projects, features, agents or inbox itself, and MUST NOT perform any SpecForge action itself, such as starting or closing a feature or answering an agent. All actions go through the Neovim dashboard, with its confirmations and audit as today.
- **FR-007**: Inside the SpecForge tab, every dashboard feature that works with the Herdr TUI today (004–010, 013) MUST work unchanged. This includes the inbox, answering, the judge and feature workspaces.
- **FR-008**: Before it changes anything, the plugin MUST check that Neovim is available. If it is missing, a Herdr notification MUST say so, and nothing is changed. SpecForge itself MUST be checked inside the SpecForge tab, by the developer's own Neovim. If it is missing, the tab MUST say so and how to get it, instead of showing an empty or broken tab.
- **FR-009**: If the focused workspace has no folder, or its folder is not in a Git repository, a Herdr notification MUST say so, and the plugin MUST change nothing. If the repository is not registered in SpecForge, the plugin MUST open the SpecForge tab in the focused workspace, where the dashboard says how to register it. The plugin MUST NOT create a workspace for an unregistered repository, or go to one (Constitution V).
- **FR-010**: The plugin MUST stay within SpecForge's boundaries. It reads only the focused workspace's folder, which the developer chose, and SpecForge's registry of approved projects. It creates a workspace only for a registered project, uses no network of its own and never merges, pushes or deploys. Its README MUST list every command the plugin runs, because Herdr does not sandbox plugins.
- **FR-011**: The 012 mod MUST keep working unchanged. Adding the plugin MUST NOT change the mod's files, recipe, keys or gallery listing.
- **FR-012**: The repository MUST meet the plugin marketplace's listing requirements. Planning MUST confirm these against Herdr's published documentation and record them. Adding the `herdr-plugin` topic to the public repository MUST wait for the maintainer's acceptance of this slice.
- **FR-013**: The plugin MUST be tested against an isolated Herdr TUI session (isolated home and configuration), never against the developer's own Herdr session or plugin registry.
- **FR-014**: The README MUST describe both ways to use SpecForge with Herdr: the TUI plugin (full integration) and the app mod (agents read-only). It MUST say which one to choose for which front end.
- **FR-015**: VISION.md MUST list this slice in its delivery sequence and renumber Evidence Hooks & Completion Gate after it.

### Key Entities

- **Plugin package**: the folder with the `herdr-plugin.toml` manifest and the commands it names: the action, the key binding and the tab pane. There is no installer.
- **SpecForge tab**: the Herdr tab, holding one plugin-owned pane, that runs Neovim with SpecForge's dashboard. There is at most one per project, in the workspace of the project's main checkout, and it keeps running while another tab or workspace is shown.
- **Marketplace listing**: the entry Herdr's plugin marketplace shows for the repository: repository name, description and the manifest's name and version.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: On a clean isolated setup, the plugin installs with Herdr's plugin command, and Herdr reports no manifest warnings. The only other step is the README's key block (FR-004).
- **SC-002**: After install, one key press shows SpecForge's dashboard for the focused workspace's project in 10 of 10 tries, from the main checkout's workspace and from feature worktree workspaces. Pressing the key again after switching away returns to the same session, and the project never has more than one SpecForge tab.
- **SC-003**: Installing and then uninstalling the plugin leaves the developer's Herdr configuration and plugin list exactly as they were before.
- **SC-004**: From the SpecForge tab, the developer starts a feature with an agent and answers one inbox item, with the same results and audit records as from a Neovim session started by hand.
- **SC-005**: After the plugin is added, the 012 mod still installs and opens SpecForge in the Herdr app, following its recipe unchanged.
- **SC-006**: Every item on the marketplace listing checklist passes or has a recorded reason before the slice is accepted.
- **SC-007**: The maintainer uses the plugin in their Herdr TUI for one working session (dogfooding) and accepts it.

## Assumptions

- Feasibility was confirmed on the installed Herdr TUI 0.9.5 (`herdr plugin` exists, and the plugin list is empty). The plugin documentation for v0.9.5 describes manifests, actions, `[[keys.command]]` bindings, event hooks and plugin panes (overlay, popup, split, tab, zoomed). Planning validates the capabilities this slice uses against the installed version, per Constitution VII.
- Placement: confirmed live on Herdr 0.9.5 (research R2–R4). A plugin pane in its own tab keeps running while another tab or workspace is shown. `herdr plugin pane focus` switches to it across workspaces. The main workspace is found from Herdr's worktree provenance, and created with `herdr workspace create` when it is missing.
- Default key: `prefix+f` is free in Herdr 0.9.5's default key map. Planning found that a plugin cannot ship this binding in its manifest (research R5). The README gives the block the developer adds to their own Herdr configuration; FR-002 still forbids the plugin from editing it.
- Plugin action contexts and event hooks (for example `worktree.created`) are not used in this slice. The plugin opens SpecForge and does nothing else.
- The plugin lives in the public repository `ancsingabor/specforge.nvim` (published 2026-12-14), like the 012 mod. Its Apache-2.0 licence covers it. Herdr installs from a GitHub `owner/repo/subdir` path, so the plugin can sit in a subfolder.
- macOS is the supported platform for this slice. Linux is listed in the manifest only if planning checks it.
- Listing requirements from Herdr's documentation (v0.9.5): a public, non-archived, non-fork GitHub repository with the topic `herdr-plugin` and a valid `herdr-plugin.toml` on the default branch. There is no submission or review, and the index refreshes about every 30 minutes. No preview image is required.
- Numbering: 013 is the token counter (merged). This slice is 014, and Evidence Hooks & Completion Gate becomes 015.

## Out of Scope

- Changing the 012 mod, or Herdr-app agent features (answering or the inbox for app agents).
- A native panel or status-bar UI. Herdr plugin v1 offers terminal panes only.
- Plugin event hooks, notifications or context-menu actions, for example opening the feature of a focused agent pane. These are a possible later slice.
- Changing SpecForge's Neovim behaviour, except what the plugin needs to open the dashboard for a given folder.
- Remote Herdr sessions, Linux and Windows.
- Publishing a new release or adding the marketplace topic before the maintainer accepts the slice.

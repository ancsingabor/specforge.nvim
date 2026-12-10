# Feature Specification: SpecForge Mod for the Herdr App

**Feature Branch**: `012-specforge-mod-for-herdr`

**Created**: 2026-12-10

**Status**: Draft

**Input**: User description: "we need a specforge mod, that can be listed here in herdr mods. https://herdr.dev/gallery/?type=mods They already have an nvim one if that helps Read ~/.config/herdr-app/AGENTS.md, then add this mod: https://github.com/ChmaraX/herdr-nvim/tree/main/herdr-app"

## Context

Herdr now has two front ends:

- **The Herdr TUI** (the terminal app, 0.9.5 on the maintainer's machine). SpecForge 004–010 integrate with it.
- **The Herdr app** (a desktop window over herdr-core). Its extensions are **mods**: panels, keys and layouts kept as files in the app's own configuration folder. The app's gallery lists mods under "Mods". An app agent installs a mod when given a pointer such as "Read ~/.config/herdr-app/AGENTS.md, then add this mod: <link>".

herdr-nvim is the reference: a Neovim plugin that also ships an app mod. Its repository has a `herdr-app/` folder with a recipe for the app's agent (`RECIPE.md`), an installer, default keys (`keys.json`), the mods themselves and a preview image.

This slice gives SpecForge the same: a mod that an app user can add from a link, and that shows up in the gallery. It is the companion mod that the open-source release plan (slice 011) waits for: SpecForge is published only once this slice is accepted. This slice does not publish anything.

The quoted text "Read ~/.config/herdr-app/AGENTS.md, then add this mod: …herdr-nvim…" is the gallery's install line for herdr-nvim, given here as the example to follow. This slice does not install herdr-nvim.

## Clarifications

### Session 2026-12-10

- Q: When someone opens SpecForge inside the Herdr app, what should they get? → A: A launcher: a pane in the app runs SpecForge's existing Neovim dashboard, with everything it can already do; Neovim and SpecForge must be installed.
- Q: Should SpecForge's agent features also work for agents running in the Herdr app in this slice? → A: Read-only: Herdr-app agents appear under their features with their live state; the inbox, answering, the judge and feature workspaces stay Herdr-TUI only, and the recipe says so.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add SpecForge to the Herdr app from one line (Priority: P1)

A developer who uses the Herdr app finds SpecForge in the gallery. They give the app's agent the gallery's install line ("Read ~/.config/herdr-app/AGENTS.md, then add this mod: <SpecForge link>"). The agent reads SpecForge's recipe, tells the developer what will be installed and changed, and with their consent adds the mod. The recipe's upgrade steps update it, and its removal steps take out everything it added.

**Why this priority**: Without a working install from the gallery line there is nothing to list. Every other story depends on it.

**Independent Test**: On a machine with the Herdr app running under an isolated home, follow only the recipe. Check that the mod loads (the app's own mod check passes, no error file appears), that the recipe's list of changes matches what changed, and that the recipe's removal steps restore the previous files.

**Acceptance Scenarios**:

1. **Given** the Herdr app is running and SpecForge's mod is not installed, **When** the app's agent follows the recipe, **Then** it first tells the developer what the install downloads, runs and changes, and installs only after the developer agrees.
2. **Given** the install has finished, **When** the app reloads its mods, **Then** the SpecForge mod loads without errors and its keys are bound wherever they were free.
3. **Given** a key the mod would use is already bound, **When** the mod is installed, **Then** the developer's binding is kept and the recipe or install output says which SpecForge key was not bound.
4. **Given** the mod is installed, **When** the app's agent follows the recipe's upgrade steps, **Then** it upgrades in place, with no duplicated keys, mods or layout changes.
5. **Given** the mod is installed, **When** the app's agent follows the recipe's removal steps, **Then** every file, key and layout change it made is removed, and nothing the developer added is touched.
6. **Given** a prerequisite is missing (see FR-006), **When** the app's agent follows the recipe, **Then** it stops before changing anything and says what is missing and how to get it.

---

### User Story 2 - Use SpecForge inside the Herdr app (Priority: P1)

Inside the Herdr app, the developer presses the SpecForge key (or clicks its button) and a pane opens running SpecForge's own Neovim dashboard for the current space's repository: its features, their phases, the agents working on them and the inbox. Pressing it again puts it away. Everything SpecForge offers in Neovim works there unchanged, because it is the same dashboard. The mod draws no SpecForge screens of its own.

**Why this priority**: The mod must be useful on its own, not only installable; this is what a gallery visitor sees.

**Independent Test**: In the app, with a Spec Kit repository open in a space, open SpecForge and check that its pane runs SpecForge's Neovim dashboard for that repository and that one of its existing actions (for example opening a spec) works.

**Acceptance Scenarios**:

1. **Given** a space whose folder is inside a registered Spec Kit project, **When** the developer opens SpecForge, **Then** it shows that project's features and phases, as the Neovim dashboard does.
2. **Given** a space whose folder is not a Spec Kit project, **When** SpecForge is opened, **Then** it says so and how to register a project, and changes nothing.
3. **Given** SpecForge is open, **When** the developer presses its key again, **Then** its pane closes and the space's other panes return to how they were.
4. **Given** SpecForge is open in one space, **When** the developer switches to another space and presses the key there, **Then** SpecForge opens for that space's repository in its own pane; each space keeps its own SpecForge pane, and the first one is unchanged when the developer switches back.
5. **Given** SpecForge was closed with its key, **When** it is opened again in the same space, **Then** the same Neovim session comes back as it was (buffers, cursor), not a new one.

---

### User Story 3 - Agents in the Herdr app appear in SpecForge (Priority: P2)

Agents the developer runs in the Herdr app show up in SpecForge's dashboard as they do from the TUI: under their feature, with their live state (004's view, including the 010 roll-up counts). This is read-only in this slice: the inbox, answering, the judge and starting or closing feature workspaces keep working with the Herdr TUI only.

**Why this priority**: Agent coordination is most of SpecForge's value since 004, but the app runs agents through herdr-core, which SpecForge does not read today.

**Independent Test**: Start an agent in the app in a feature's worktree; check that SpecForge lists it under that feature with the state the app shows.

**Acceptance Scenarios**:

1. **Given** an agent running in the Herdr app on a feature's worktree, **When** SpecForge is shown, **Then** the agent is listed under that feature with its current state.
2. **Given** that agent changes state in the app (working, blocked, idle, done), **When** the dashboard refreshes, **Then** the agent row and the roll-up counts show the new state.
3. **Given** a Herdr-app agent is blocked or waiting, **When** the inbox is shown, **Then** it is not listed there, and the dashboard says that answering Herdr-app agents is not supported yet.
4. **Given** the developer presses an action key that needs the Herdr TUI (start a feature with an agent, answer, close a workspace) and only the Herdr app is running, **When** the action is chosen, **Then** SpecForge refuses before doing anything and says the action needs the Herdr TUI.
5. **Given** both the Herdr TUI and the Herdr app run agents, **When** the dashboard is shown, **Then** agents from both are listed, each under its feature, and each says which one it runs in.
6. **Given** the Herdr app is not running, **When** the dashboard is shown, **Then** it behaves exactly as today (004–010).

---

### User Story 4 - Listed in the gallery (Priority: P2)

A gallery visitor sees SpecForge under Mods with a preview image, a one-line description and a link to its repository, and can install it with the gallery's line.

**Why this priority**: Listing is the goal the maintainer named, but it depends on the public repository (slice 011's publication), so this slice prepares it and checks it, without publishing.

**Independent Test**: Check the repository against the gallery's listing requirements (as found in planning) with a checklist; every item passes or has a recorded reason.

**Acceptance Scenarios**:

1. **Given** the repository is prepared, **When** the listing checklist is run, **Then** it has a preview image of the mod in use, a short description, the recipe for the app's agent and everything else the gallery requires.
2. **Given** the repository is not yet public, **When** this slice is accepted, **Then** nothing has been published, and the publication checklist from 011 includes the steps that get SpecForge listed.

---

### Edge Cases

- The Herdr app is not installed, or is older than the version the mod needs: the install stops and says which version is needed.
- The Herdr TUI and the Herdr app are both installed: the mod does not change the TUI's setup, and SpecForge in Neovim keeps working as before.
- Neovim, or SpecForge in that Neovim, is missing when the mod needs it: the mod says which one is missing instead of opening an empty or broken pane.
- The space is on a remote machine: the mod says remote spaces are not supported in this slice.
- The developer's layout is one of their own (not the shipped one): the install does not overwrite it; it adds SpecForge in a way the recipe describes, or tells the developer how to add it.
- The app reports an error file for the mod after an app update: the developer is told by the app's normal mechanism; the recipe says how to reinstall.
- The space's folder is a worktree of a registered project: SpecForge shows that project, with the worktree as in 010.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The repository MUST contain a Herdr-app mod package in its own top-level folder (as herdr-nvim does), kept apart from SpecForge's Neovim core, so that the core does not depend on the Herdr app.
- **FR-002**: The package MUST include a recipe written for the Herdr app's agent that says, before any change, what the install downloads, what it runs, what it reads and which of the app's files it changes; and that asks the agent to tell the developer this and get their agreement first.
- **FR-003**: The install MUST be repeatable: running it again upgrades in place, and the recipe's removal steps remove every change it made and nothing else.
- **FR-004**: The install MUST NOT replace a key the developer has already bound, and MUST NOT overwrite a layout the developer made; it MUST say what it left out.
- **FR-005**: After install, the app's own mod check MUST pass for every mod the package adds, and the app MUST show no error file for them.
- **FR-006**: The install MUST check its prerequisites (Herdr app version, Neovim, and SpecForge installed in that Neovim) before changing anything, and MUST stop with a clear message if one is missing.
- **FR-007**: The mod MUST open and close a pane running SpecForge's Neovim dashboard for the current space's repository with one key and one command-palette entry. Each space has its own SpecForge pane: the key acts on the pane of the space shown, which opens for that space's repository.
- **FR-008**: The mod MUST be a launcher only: it MUST NOT draw SpecForge's projects, features, agents or inbox itself. What the developer sees and does is SpecForge's Neovim dashboard, unchanged.
- **FR-009**: The mod MUST NOT perform any SpecForge action itself (starting or closing a feature, answering an agent); all actions go through the Neovim dashboard, with its confirmations and audit as today.
- **FR-010**: The mod MUST stay within the same boundaries as SpecForge: it reads only registered, user-approved folders, uses no network except what the install recipe names, and never merges, pushes or deploys.
- **FR-011**: The repository MUST include what the gallery needs to list the mod (at least a preview image and a short description); planning MUST establish the gallery's actual listing requirements and record them.
- **FR-012**: The package MUST be checked against the Herdr app under an isolated home and configuration folder, never against the developer's own Herdr app or TUI session.
- **FR-013**: VISION.md MUST list this slice in its delivery sequence and renumber Evidence Hooks & Completion Gate after it.
- **FR-014**: SpecForge MUST read the agents that the Herdr app runs (through herdr-core's published interface) and show them in the dashboard under their features, with their live state, using 004's feature-mapping rule and 010's roll-up counts.
- **FR-015**: Reading Herdr-app agents MUST be read-only: SpecForge MUST NOT send input to, start, stop or relabel any Herdr-app agent or workspace in this slice (the mod's label on its own launcher terminal, FR-007, is not an agent and is excepted). The inbox, answering, the judge and feature workspaces MUST keep working with the Herdr TUI only, and any action needing them MUST refuse with a clear message when only the Herdr app is available.
- **FR-016**: The recipe MUST state that Herdr-app agents are shown read-only and which SpecForge features still need the Herdr TUI.

### Key Entities

- **SpecForge pane**: the app pane running Neovim with SpecForge's dashboard, one per space, kept while hidden.
- **Mod package**: the folder of everything the Herdr app needs — the mods, default keys, the recipe and the preview image. There is no installer: the app's agent adds, upgrades and removes the mod from the recipe.
- **Recipe**: instructions for the Herdr app's agent: what to tell the developer, how to add, upgrade and remove the mod.
- **Gallery listing**: the public entry (name, description, preview, link) that the gallery shows for the repository.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Starting from the gallery's install line alone, the app's agent installs the mod on a clean isolated setup with no other instructions, and the developer is told what changes before any change is made.
- **SC-002**: After install, SpecForge's Neovim dashboard opens in the app with one key press for the space's repository in 10 of 10 tries, and reopening it after a close shows the same session.
- **SC-003**: Adding the mod and then following the recipe's removal steps leaves the app's configuration folder identical to before, apart from files the app itself rewrites on start.
- **SC-004**: Installing over a setup where every SpecForge key is already taken leaves all 100% of the developer's bindings unchanged.
- **SC-005**: Every item on the gallery listing checklist passes or has a recorded reason before the slice is accepted.
- **SC-006**: The maintainer installs and uses the mod in the Herdr app for one working session (dogfooding) and accepts it.

## Assumptions

- The mod lives in the SpecForge repository (a `herdr-app/` folder), like herdr-nvim's, not in a separate repository. Slice 011's licence (Apache-2.0) covers it.
- The gallery's listing rule comes from the Herdr app's own agent guide: a public GitHub repository with the mod folder, `RECIPE.md`, `preview.png` and the topic `herdr-mod` (research R1).
- The Herdr app 0.1.21 and herdr-core 0.1.23 were installed on the maintainer's machine on 2026-12-10 with their consent; tests use an isolated home and their own herdr-core session.
- Mods are JavaScript programs for the app's own native UI (no HTML or web view), and the app can show a live terminal inside a pane, which is how herdr-nvim shows Neovim; the SpecForge pane relies on this. Planning validates this against the installed app version, per Constitution VII.
- herdr-core lists agents with their folder and state (`hc ls --json`) and gives their labels per terminal (`hc get`); confirmed live at planning (research R5). Any `hc` call starts a stopped core, so SpecForge calls `hc` only when the core's socket answers.
- macOS is the supported platform for this slice; Linux and Windows are not checked.
- Publishing the repository and the gallery listing itself happen at 011's publication, after this slice is accepted.
- Numbering: 011 is the open-source release slice (on its own branch); this slice is 012, and Evidence Hooks & Completion Gate becomes 013.

## Out of Scope

- Publishing the repository or submitting the listing (011's publication step).
- Changing SpecForge's Neovim behaviour, except what the mod needs to open the dashboard and the read-only Herdr-app agent view (FR-014).
- Inbox, answering, the judge and feature workspaces for Herdr-app agents — a later slice.
- A native app panel that draws SpecForge's status itself (option B/C of the scope question) — a possible later slice.
- A Herdr TUI plugin (the TUI's `herdr-plugin` marketplace) — a possible later slice.
- Remote spaces, Linux and Windows.
- Installing herdr-nvim or any other third-party mod.

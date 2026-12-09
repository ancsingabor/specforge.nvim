# Feature Specification: UX Improvements, Part Two — Project Tree

**Feature Branch**: `010-ux-improvements-part-two`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description: "Project Tree (UX, second pass): the dashboard groups each repository's folders the way Git lays them out, and collapsed rows summarise their agents. Findings from dogfooding 008. … (1) Worktrees under their project (option A, chosen by the maintainer over a feature-centric list) … (2) Missing worktrees … (3) Agent roll-up … (4) Everything that works per folder today keeps working … Out of scope: a feature-centric list that merges worktree and main copies (option B), new actions, changes to agents, the inbox or the judge, Evidence Hooks. This spec supersedes 001's FR-002 … It also updates VISION.md: the Project Tree candidate becomes 010, and Evidence Hooks & Completion Gate moves to 011."

Today the project list is flat: one entry per registered folder (001 FR-002, decided before SpecForge created worktrees). Since 005, every feature started with `n` adds its worktree as another top-level entry. Dogfooding 008 showed what this costs:

- Nothing on screen connects `specforge.worktrees/008-ux-improvements` to `specforge`.
- Every worktree repeats all of the project's features (001–009 were listed twice).
- A removed worktree lingers as a top-level UNAVAILABLE entry.
- The maintainer looked for an agent under the main checkout's copy of a feature, while it was listed only under the worktree entry further down.
- With everything collapsed, the dashboard says "4 agents" but not where they are or whether one needs the developer.

This slice changes only how the dashboard groups and summarises what it already observes. It adds no action and changes no agent, inbox, judge or audit behaviour.

**Supersedes**: 001 FR-002's sentence "Separate registered worktrees of the same repository MUST appear as separate entries, each showing its folder path and only its local features." FR-001 to FR-005 below replace it. The rest of 001 FR-002 (recognising projects by the Spec Kit layout, listing each canonical path once) still applies.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See each worktree under its project (Priority: P1)

The developer opens the dashboard. Each repository appears once, as its main checkout with its branch and its features. The linked worktrees of that repository are nested under it. Each worktree row shows its folder, its branch, its Herdr workspace and its agents, and lists only the feature its branch is for, plus any other feature that branch changed. Separate clones of the same project remain separate entries.

**Why this priority**: It removes the duplicated feature lists and puts each agent where the developer looks for it, which were the main dogfooding complaints. The other stories build on this grouping.

**Independent Test**: With a scratch repository that has a main checkout, two linked worktrees (one on a feature branch that also edits a second feature's spec, one on a non-feature branch) and a separate clone, all registered, render the dashboard with Herdr offline. Check that there are exactly two project entries, that the two worktrees are nested under the first, and that each worktree lists exactly the expected features.

**Acceptance Scenarios**:

1. **Given** a main checkout and a registered linked worktree of the same repository, **When** the dashboard is shown, **Then** there is one project entry for the main checkout, showing its branch and all its features, and the worktree is nested under it, not listed at the top level.
2. **Given** a worktree on branch `010-x`, whose specs folder holds `001`–`010`, and whose branch changed only files of `010-x`, **When** it is shown, **Then** it lists only `010-x`.
3. **Given** a worktree whose branch also changed files under another feature's spec folder (committed, uncommitted or untracked), **When** it is shown, **Then** it lists its own feature and that other feature, and the other feature is marked as changed on this branch.
4. **Given** a worktree on a branch that matches no feature, or on no branch (detached), **When** it is shown, **Then** it shows the branch (or "detached") and only the features that branch changed, and says when there are none.
5. **Given** a separate clone of the same project, registered too, **When** the dashboard is shown, **Then** the clone is its own project entry with its own worktrees.
6. **Given** Herdr is not running, **When** the dashboard is shown, **Then** the grouping, branches and feature lists are the same as with Herdr running. Only the workspace and agent details say that Herdr is unavailable, as today.
7. **Given** a worktree with an agent, **When** the developer looks for that agent, **Then** it is under that worktree's row (and its feature there), never under the main checkout's copy of the same feature.

---

### User Story 2 - See at a glance where agents are and which need me (Priority: P1)

With everything collapsed, each project row counts the agents of all its checkouts by state, for example "agents: 1 blocked, 2 working, 1 idle". The header line counts all agents across projects, for example "4 agents: 1 working, 3 idle". Blocked and waiting counts are coloured with 008's state styles, so the developer sees which project needs them without expanding anything.

**Why this priority**: It answers the second dogfooding complaint and is the reason to collapse the tree at all. It is independently useful even on today's flat list.

**Independent Test**: From a fixed snapshot with agents in several states spread over a main checkout and two worktrees of one project, and one agent in a second project, render the collapsed dashboard. Check the header text, each project row's counts, and that only the blocked, waiting and working counts carry a style.

**Acceptance Scenarios**:

1. **Given** a project whose checkouts hold 1 blocked, 2 working and 1 idle agent, **When** its row is collapsed, **Then** it shows "agents: 1 blocked, 2 working, 1 idle".
2. **Given** 4 agents in total (1 working, 3 idle), **When** the dashboard is shown, **Then** the header says "4 agents: 1 working, 3 idle", and still names agents outside registered projects as today.
3. **Given** a project row's counts, **When** it is shown, **Then** only the blocked, waiting and working counts use 008's blocked, waiting and working styles. Other counts are plain, and feature rows keep their 008 styling unchanged.
4. **Given** a project with no agents, or Herdr unavailable, uncertain or connecting, **When** its row is shown, **Then** it says so with the same words feature rows use today ("none", "Herdr unavailable", "uncertain", "connecting…"), and shows no counts.

---

### User Story 3 - See a removed worktree where it belonged (Priority: P2)

A registered worktree's folder has been removed. The dashboard shows it under its project as missing, with how to remove it, instead of as a top-level UNAVAILABLE entry.

**Why this priority**: It is a small, frequent annoyance after a feature is finished, but nothing is lost while it is shown at the top level.

**Independent Test**: Register a linked worktree, delete its folder (with and without Git still recording it), and render the dashboard. Check that it appears under its project marked missing with the removal hint, and that `x` on it removes only its registration.

**Acceptance Scenarios**:

1. **Given** a registered worktree whose folder is gone, **When** the dashboard is shown, **Then** it appears under its project as missing, with its last known folder and branch if known, and a hint naming the key that removes it from SpecForge.
2. **Given** Git still records that worktree, **When** it is shown, **Then** the hint also says that Git still lists it and names the Git command the developer can run to clear it. SpecForge never runs it.
3. **Given** a missing worktree whose project cannot be determined, **When** the dashboard is shown, **Then** it is listed at the top level, marked missing, with the same hint.
4. **Given** the developer presses `x` on a missing worktree and confirms, **Then** only that registration is removed, and no file, branch or Git record is touched.

---

### User Story 4 - Everything per folder keeps working (Priority: P1)

Every action that works per folder today works the same on the nested rows: opening a spec from a worktree opens that worktree's copy, and `n`, `w`, `A`, `X`, `f`, `x`, the inbox and agent placement behave as before.

**Why this priority**: The regrouping must not break the daily workflow that 001–009 built.

**Independent Test**: Run the existing offline suites, adjusted only for the new grouping, plus one check per action from a worktree row.

**Acceptance Scenarios**:

1. **Given** a feature listed under a worktree, **When** the developer opens one of its artifacts, **Then** the worktree's copy opens, not the main checkout's.
2. **Given** any row of a project (main checkout, worktree, feature or agent), **When** the developer presses `n`, **Then** the new feature is started for that repository exactly as today, and its worktree appears nested under the project.
3. **Given** a feature row under a worktree, **When** the developer uses `w`, `A`, `X` or `f`, **Then** the action acts on that feature in that worktree exactly as today.
4. **Given** the developer registers, discovers or removes folders, **Then** registration, discovery and removal mean what they mean today; only where the folders are shown changes.

---

### Edge Cases

- **Main checkout not registered**: a registered linked worktree whose main checkout is not registered is still nested under a project entry for its repository. That entry names the main checkout's folder, says it is not registered, and lists no features of its own.
- **Main checkout missing**: the repository's Git data lived in the main checkout, so Git cannot be read for its worktrees either. They fall back to flat entries with Git's reason (FR-016). *(Corrected at planning, research R2.)*
- **Bare repository**: SpecForge keeps 005's refusal ("bare or no worktrees"). A registered worktree of a bare repository stays a flat entry, with that reason. *(Narrowed at planning, research R2.)*
- **Two Spec Kit projects in one checkout** (for example subfolders of a monorepo): they stay separate entries as today. Only the top folder of a linked worktree is nested.
- **A registered folder that is not a Git repository**: it stays its own project entry as today, with no branch and no nesting.
- **A worktree on the main checkout's branch's tip, or merged into it**: it lists its own feature only, since its branch changed nothing beyond that.
- **The branch name matches no spec folder yet** (005's "not specified yet"): the worktree lists the feature with that phase, as today.
- **Git cannot be read** (missing binary, corrupt repository, timeout): the affected folders fall back to today's flat entries, each marked with the reason, and the rest of the dashboard is unaffected.
- **Agent outside every registered folder**: counted in the header as "outside registered projects", as today, and in no project row.
- **Agent state is uncertain** (004 FR-005): project rows and the header say "uncertain" instead of giving counts that Herdr has not confirmed.
- **Many worktrees**: they are listed in a stable order, so rows do not jump between refreshes.
- **Names and paths from Git or Herdr** (branch, folder, workspace name) are untrusted and are sanitized and shortened like other untrusted text.

## Requirements *(mandatory)*

### Functional Requirements

**Grouping (replaces 001 FR-002's per-worktree entries)**

- **FR-001**: Registered folders that Git reports as sharing a repository (the same common Git directory) MUST appear as one project entry. The repository's main checkout MUST be the project row. Its linked worktrees MUST be nested under it. Separate clones MUST stay separate project entries.
- **FR-002**: The project row MUST show the main checkout's folder, its branch, and all of its features, as today's project entry does.
- **FR-003**: Each worktree row MUST show its folder, its branch (or "detached"), its Herdr workspace (or that it has none, or that Herdr is unavailable), and its agents.
- **FR-004**: A worktree row MUST list only (a) the feature its branch is for, that is the feature whose name equals the branch name, or Spec Kit's current feature set in that worktree, and (b) any other feature with a file under its spec folder that differs between the worktree and the point where its branch left the main checkout's branch, counting committed, uncommitted and untracked changes, and (c) any feature an agent in that worktree is placed on, so no agent disappears from the tree. Features listed only because of (b) MUST be marked as changed on this branch. If none applies, the row MUST say there is no feature for this branch. *(Rule (c) was added at planning, research R3: placement is per checkout over all its features, so an agent placed on another feature would otherwise not be shown, which breaks US1-7 and FR-013.)*
- **FR-005**: Grouping, branches and feature lists MUST be computed from Git and the files alone. They MUST be the same whether or not Herdr is running, except for FR-004's rule (c): it lists a feature only because an agent is placed there, so it applies only while Herdr's agents are observed. *(Exception added after analysis, finding I1.)* SpecForge MUST only read Git state and MUST NOT change any repository, its index or its worktree records.
- **FR-006**: Worktrees MUST be listed under their project in a stable order (by path), and each MUST keep its own expanded or collapsed state across refreshes, as projects do today.

**Missing worktrees**

- **FR-007**: A registered worktree whose folder no longer exists MUST be shown under its project, marked missing, with its last known folder and branch when known. It MUST NOT appear as a top-level UNAVAILABLE entry when its project can be determined, from Git's worktree records or from SpecForge's last observation of that folder. Otherwise it MUST be shown at the top level, marked missing.
- **FR-008**: A missing worktree MUST show how to remove it: the key that removes it from SpecForge's registry, and, when Git still records the worktree, that Git still lists it and which Git command clears it. SpecForge MUST NOT run that command or change Git's records.

**Agent roll-up**

- **FR-009**: A collapsed project row MUST show the agents of all its checkouts (main checkout and worktrees), counted by state, for example "agents: 1 blocked, 2 working, 1 idle". Each agent MUST be counted once: as `waiting` when it has an open 007 waiting item, otherwise under its Herdr state. The order is blocked, waiting, working, idle, done, starting, unknown, ended. A collapsed worktree row MUST show its own agents the same way. *(Waiting defined at planning, research R5: it is an inbox item kind, not a Herdr state.)*
- **FR-010**: The header line MUST keep today's total, which counts all agents, outside agents included. It MUST break that total down by state with FR-009's rule, for example "4 agents: 1 working, 3 idle", so the counts add up to the total. It MUST keep today's count of agents outside registered projects. *(Clarified after analysis, finding I2: the total keeps its meaning.)*
- **FR-011**: On project and worktree rows and in the header, only the blocked, waiting and working counts MUST use 008's blocked, waiting and working styles. Other counts MUST be unstyled. *(Working added after dogfooding: the maintainer wanted busy agents visible at a glance; it keeps 008's working colour, not waiting's, so "busy" never looks like "needs you".)* Feature and agent rows MUST keep their 008 styling unchanged. Every count MUST carry its state word (008 FR-003).
- **FR-012**: When Herdr is connecting, unavailable, incompatible or uncertain, project rows, worktree rows and the header MUST say so with the words feature rows use today, and MUST NOT show counts.

**Nothing else changes**

- **FR-013**: Every per-folder behaviour MUST keep working on nested rows: opening an artifact opens the copy in that row's folder, `n` starts a feature for the row's repository, `w`, `A`, `X` and `f` act on the selected feature in its own checkout, `x` removes only the selected folder's registration, and the inbox and agent placement (which agent belongs to which feature) are unchanged.
- **FR-014**: Registering, discovering and removing folders MUST keep their meaning. This slice MUST NOT register or unregister any folder by itself. Only registered folders, and the main checkout of a registered worktree (FR-001, edge case), appear in the tree.
- **FR-015**: This slice MUST NOT add actions, and MUST NOT change agents, what is sent to them, the inbox, the judge, rules or the audit trail.
- **FR-016**: When Git cannot be read for a folder, that folder MUST be shown as a flat entry as today, with the reason, and the rest of the dashboard MUST be unaffected.

**Documents**

- **FR-017**: VISION.md MUST list the Project Tree as 010 (replacing the unordered candidate) and move "Evidence Hooks & Completion Gate" to 011.

### Key Entities

- **Project (repository)**: all registered folders sharing one common Git directory. Shown as the main checkout's row, with its branch and features.
- **Main checkout**: the repository's primary working folder, as Git reports it. Its branch is the base for "changed on this branch".
- **Linked worktree**: another working folder of the same repository, with its own branch, optional Herdr workspace and agents. It lists only its own feature and the features its branch changed.
- **Missing worktree**: a registered worktree whose folder is gone. It keeps its place under its project until the developer removes it.
- **Agent roll-up**: per-state agent counts for a project, a worktree, or the whole dashboard.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: On SpecForge itself, with the main checkout and every feature worktree registered, each feature appears under the main checkout once and under a worktree only when that worktree's branch is for it or changed it. No worktree repeats the full list (FR-001–FR-004).
- **SC-002**: In dogfooding, with the dashboard collapsed, the maintainer can say which project and worktree hold a blocked or waiting agent without expanding any row or opening Herdr. The maintainer confirms that the "where is my agent" complaint is resolved (FR-009–FR-011).
- **SC-003**: In 100% of the tested fixtures (main checkout plus worktrees, separate clone, missing worktree with and without Git's record, unregistered main checkout, non-Git folder, unreadable Git), the tree has the expected shape, both with Herdr running and with Herdr stopped (FR-001–FR-008, FR-016).
- **SC-004**: All existing offline suites and live checks still pass. Their actions, sent text, inbox items and audit records are unchanged, and only the expected changes in grouping and summary lines differ (FR-013–FR-015).
- **SC-005**: Opening the dashboard on SpecForge itself with at least 10 registered worktrees shows the tree without a delay the maintainer notices compared with today.

## Assumptions

- "The feature its branch is for" follows 005's convention: the branch is named after the feature, and Spec Kit's current feature points at it. Either one is enough.
- "Changed on this branch" compares against the fork point with the main checkout's branch, not its tip. So features added to the main branch later do not show up as changes in old worktrees.
- Linked worktrees that Git knows about but that the developer never registered are not added to the tree. Registration stays the developer's choice (FR-014), and `n` already registers the worktrees it creates.
- The removal hint for Git's leftover record names Git's own worktree prune command. SpecForge only shows it (005 FR-010: no changes to repositories beyond its own actions).
- Collapsed and expanded defaults for project rows stay as today. New worktree rows start collapsed.
- Tests stay lean (constitution, maintainer preference): one fixture repository covering the edge cases above, one roll-up render check, and the existing suites. The maintainer does the dogfooding.

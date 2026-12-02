# Feature Specification: Feature Workspaces

**Feature Branch**: `005-feature-workspaces`

**Created**: 2026-12-01

**Status**: Draft

**Input**: User description: "004b: start a feature as one worktree, one Herdr workspace and one label, from the dashboard"

This is slice 004b in VISION.md. Its folder is numbered 005 because the observer only recognises feature folders named `NNN-name`, so a `004b-` folder would not show up as a feature. The Human Inbox becomes 006 and Evidence Hooks 007 (see Assumptions).

Feature 004 made SpecForge observe Herdr. This slice lets SpecForge act on Herdr for the first time, in one narrow way. From the dashboard, the developer starts a feature as one Git worktree, one Herdr workspace and one feature label, which is the north star recorded in Feature 004 (one feature = one worktree = one Herdr workspace). The developer can also start a coding agent in that workspace, and can close the workspace again when the feature is done. Sending input to agents and answering blocked agents stay in the inbox slice.

## Clarifications

### Session 2026-12-01

- Q: Should this slice be numbered 005, with the later slices renumbered, or kept as "004b" with the folder rule changed? → A: Option A. It is 005, and VISION.md is updated to match (Human Inbox 006, Evidence Hooks 007). The folder rule is unchanged.
- Q: Should SpecForge only reserve the feature's number and name, or also create the spec folder? → A: Option B. It reserves the name and sets Spec Kit's local, git-ignored current feature in the new worktree to `specs/NNN-name`. It creates no spec files.
- Q: Should "close workspace" be part of this slice? → A: Option A. Yes, as specified in User Story 4 and FR-008: P3, with strict refusals, and the branch is always kept.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Start a new feature in its own workspace (Priority: P1)

The developer decides to begin a new feature in a registered project. From the dashboard, they choose "start feature" on the project and type a short name. SpecForge creates an isolated checkout of the project on a new feature branch, opens one Herdr workspace for it, and labels the workspace with the feature. The developer lands in that workspace, ready to write the spec, and the dashboard shows the new feature with its workspace.

**Why this priority**: Today this takes about six manual steps (pick the next number, create the branch, create the worktree, open a Herdr workspace there, label it, check the dashboard), and a missed label or wrong number puts agents under the wrong feature. One action that does all of it is the core of the slice.

**Independent Test**: With a scripted fake Herdr session and a scratch Git repository, start a feature called `export-csv`. Check that one branch, one worktree, one workspace and one label exist, that they all name the same feature, and that the dashboard lists it.

**Acceptance Scenarios**:

1. **Given** a registered project whose highest feature number is 004 in every checkout and branch, **When** the developer starts a feature named `export-csv`, **Then** SpecForge creates branch `005-export-csv`, a worktree of the project on that branch, and one Herdr workspace in that worktree labelled with feature `005-export-csv`, and focuses that workspace.
2. **Given** that feature has just been started, **When** the dashboard is shown, **Then** feature `005-export-csv` appears under the project with its worktree, its workspace and the phase "not specified yet", and any agent in that workspace is placed under it by the label.
3. **Given** the developer then creates the feature's spec in the worktree with Spec Kit, **When** the dashboard refreshes, **Then** the same feature shows the phase derived from its artifacts, with no second entry for it.
4. **Given** the developer opens "start feature", **When** they cancel, or before they confirm, **Then** nothing is created, and the confirmation shows the branch name, worktree folder and base it will use.

---

### User Story 2 - Start an agent with the feature (Priority: P2)

When starting a feature, or later on a feature that has a workspace but no agent, the developer wants a coding agent to start in that workspace, so that they can begin the spec straight away.

**Why this priority**: The workspace is useful without an agent (the developer can start one by hand), but starting it in the same action removes the last manual step. The agent is whatever the developer has configured; SpecForge names no agent of its own.

**Independent Test**: With an agent kind configured, start a feature with "and start an agent". Check that the fake Herdr session received one request to start that agent kind in the new workspace, in the worktree folder, and that the dashboard lists the agent under the feature by its label.

**Acceptance Scenarios**:

1. **Given** an agent kind is configured, **When** the developer starts a feature and chooses to start an agent, **Then** one agent starts in the feature's workspace, in the worktree folder, and appears under the feature in the dashboard.
2. **Given** no agent kind is configured, **When** the developer starts a feature, **Then** the option to start an agent is not offered, and the dashboard says how to configure one.
3. **Given** a feature with a workspace and no agent, **When** the developer uses the "start agent" action on it, **Then** one agent starts in that workspace.
4. **Given** the agent fails to start, **When** this is reported, **Then** the worktree, workspace and label are kept, and the dashboard names the failure.

---

### User Story 3 - Open an existing feature in its own workspace (Priority: P2)

A feature already exists, for example a spec written on the main checkout or a branch created earlier, but it has no worktree or no workspace yet. The developer wants to bring it into the same one-feature-one-workspace shape without creating a second copy of it.

**Why this priority**: Features started before this slice, such as the ones in SpecForge itself, would otherwise never get a workspace.

**Independent Test**: In a scratch repository with an existing branch `003-reports` and no worktree for it, use "open in workspace" on feature 003. Check that a worktree is created for the existing branch with no new branch, and that one labelled workspace opens. Repeat on a feature that already has a labelled workspace and check that it is only focused.

**Acceptance Scenarios**:

1. **Given** a feature whose branch exists but has no worktree, **When** the developer uses "open in workspace", **Then** SpecForge creates a worktree on that existing branch, opens one labelled Herdr workspace there and focuses it. No branch is created.
2. **Given** a feature that already has a worktree but no labelled workspace, **When** the developer uses "open in workspace", **Then** one labelled workspace opens in the existing worktree.
3. **Given** a feature that already has a labelled workspace, **When** the developer uses "open in workspace", **Then** that workspace is focused and nothing new is created.
4. **Given** a feature that exists only as a spec folder, with no branch of its name, **When** the developer uses "open in workspace", **Then** SpecForge offers to create the branch from the confirmed base and then proceeds as in scenario 1.

---

### User Story 4 - Close a finished feature's workspace (Priority: P3)

When a feature is merged or abandoned, the developer wants to remove its workspace and worktree from the dashboard in one action, without losing work.

**Why this priority**: Without it, finished worktrees and workspaces pile up. It comes last because it is destructive, and the developer can still do it by hand.

**Independent Test**: In a scratch repository, close a feature whose worktree is clean and check that the workspace and worktree are gone and the branch is kept. Repeat with uncommitted changes, with a running agent, and with commits not on any other branch, and check that each is refused or asks for explicit confirmation as required.

**Acceptance Scenarios**:

1. **Given** a feature whose worktree has no uncommitted changes and no agent running, **When** the developer uses "close workspace" and confirms, **Then** its Herdr workspace is closed and its worktree is removed. The branch and its commits are kept.
2. **Given** the worktree has uncommitted or untracked changes, **When** the developer uses "close workspace", **Then** SpecForge refuses and lists the changed files.
3. **Given** an agent in the workspace is working or blocked, **When** the developer uses "close workspace", **Then** SpecForge refuses and names the agent.
4. **Given** the worktree is the project's main checkout, **When** the developer uses "close workspace", **Then** only the feature's label is removed from that workspace. The workspace stays open, and the checkout is never removed. *(Changed after Review 1 L3, maintainer decision 2026-12-02: the main checkout's workspace may be Herdr's repository parent or the one that runs the dashboard, which FR-010 says SpecForge never closes.)*

---

### Edge Cases

- **Number collision**: the next number is taken from the highest feature number among the project's spec folders in every checkout and among its local branch names. Just before anything is created, SpecForge checks again that no branch, worktree or spec folder uses the number or name, and stops if one does. One gap remains: a branch created by another tool in the moment between that check and creation would be checked out instead of created. This is an expected limitation (plan research R5).
- **Name rules**: the short name is lowercase letters, digits and hyphens, and at most 40 characters. SpecForge offers a cleaned version of anything else (for example `Export CSV!` becomes `export-csv`) and never builds a branch or folder name from untrusted characters.
- **Branch or folder already exists**: SpecForge does not overwrite or reuse it silently. It says what exists and stops, or, for "open in workspace", uses that branch or worktree as in User Story 3.
- **Partial failure**: if a step fails after earlier steps succeeded (for example the worktree exists but the workspace could not be opened), SpecForge says which steps succeeded and which failed. Running the same action again finishes the missing steps and creates no duplicates.
- **Interrupted start** (Neovim closed or Herdr restarted midway): on the next open, the dashboard shows any feature whose branch, worktree, workspace or label is missing, and the action from User Story 3 completes it.
- **Herdr not available**: if Herdr is not running, unreachable or too old, the actions are not offered, and the reason is shown as in Feature 004 FR-006. Without Herdr, SpecForge creates no worktree either, so it leaves nothing half-made.
- **Base branch**: by default the new branch starts from the project's default branch as recorded locally. The confirmation shows the base, and the developer can change it. SpecForge never fetches from or pushes to a remote.
- **Worktree location outside approved folders**: the worktree folder must lie inside a user-approved directory (constitution V), or the start is refused with the reason. A new worktree is registered with the project automatically, so the dashboard reads it with no extra discovery step.
- **Project that is not a Git repository, or has local changes on the main checkout**: starting a feature is not offered for a non-Git project. Local changes on the main checkout do not block a start, because the new worktree does not touch them.
- **A label set by hand disagrees with the workspace's worktree branch**: Feature 004's rule applies (the label wins), and the dashboard marks the mismatch.
- **Agent output and names** are untrusted input, as in Feature 004 FR-009.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** From the dashboard, with a registered Git project selected, the developer MUST be able to start a new feature by giving a short name. Before anything is created, SpecForge MUST show the feature number, branch name, worktree folder and base, and MUST create nothing unless the developer confirms.
- **FR-002** SpecForge MUST pick the next feature number as one more than the highest feature number found in the project's spec folders across all its checkouts and in its local branch names, using the project's numbering form (`NNN-` or timestamp). It MUST refuse to start a feature whose number or name is already used by a spec folder, branch or worktree of that project.
- **FR-003** Starting a feature MUST create exactly one branch named after the feature, one Git worktree of the project on that branch, one Herdr workspace whose folder is that worktree, and one Feature 004 label (`specforge_feature`) on that workspace naming the feature. In the new worktree it MUST set Spec Kit's local, git-ignored current feature to `specs/<feature name>`, and it MUST NOT create spec files or folders. It MUST then focus the workspace. If Spec Kit later writes the feature's spec under a different folder name, the dashboard MUST flag the mismatch.
- **FR-004** The dashboard MUST list a started feature under its project as soon as its worktree exists, with the phase "not specified yet" until Spec Kit artifacts exist. When they exist, the feature MUST show their phase as one entry, not two. This adds one phase value to Feature 001's phase rules and changes nothing else in them.
- **FR-005** For each feature, the dashboard MUST show its worktree and its labelled Herdr workspace when they exist, and which of branch, worktree, workspace and label are missing.
- **FR-006** *(P2)* "Open in workspace" on an existing feature MUST create only what is missing: the branch (from a confirmed base, only when no branch of that name exists), the worktree, the workspace and the label. If all exist, it MUST only focus the workspace.
- **FR-007** *(P2)* The developer MUST be able to configure an agent, as a Herdr agent kind (one of Herdr's agent manifests) with optional arguments, for all projects or per project. When one is configured, starting a feature MUST offer to start it, and a feature with a workspace MUST offer a "start agent" action. Either way exactly one agent MUST start in the feature's workspace with the worktree as its folder. SpecForge MUST NOT ship or assume a default agent, and MUST NOT send any input to the agent after it starts (that belongs to the inbox slice).
- **FR-008** *(P3)* "Close workspace" on a feature MUST close its Herdr workspace and remove its linked worktree only after explicit confirmation, and MUST keep the branch. It MUST refuse when the worktree has uncommitted or untracked changes, or when an agent in the workspace is working or blocked, and MUST say why. It MUST never remove the project's main checkout or any worktree it cannot match to the feature.
- **FR-009** Every action in this slice MUST be safe to repeat. Running an action again after a partial failure or interruption MUST complete the missing parts and MUST NOT create a second branch, worktree, workspace or label for the same feature. After any failure, SpecForge MUST report which parts exist and which are missing.
- **FR-010** SpecForge MUST NOT fetch, push, merge, rebase, delete branches, change the main checkout's files or branch, or change any Herdr workspace, pane or label other than the ones the current action creates, focuses or closes for the selected feature. The one exception is the repository's parent workspace that Herdr opens on its own for the main checkout when none is open (plan research R1). SpecForge never closes that workspace, and never labels it. Its only change there is removing a feature's label when the developer closes that feature (US4 scenario 4, maintainer decision after Review 1). In a new worktree, the only file SpecForge writes is Spec Kit's local current-feature setting (FR-003). These are the only changes this slice makes to repositories and to Herdr.
- **FR-011** New worktrees MUST be created inside user-approved directories (constitution V; Feature 001 FR-001), and the project MUST read them as its worktrees without a separate discovery step. Short names MUST be checked against FR-002's name rules before they are used in a branch or folder name.
- **FR-012** SpecForge MUST perform these actions only through Herdr's and Git's published interfaces, behind the Feature 004 integration boundary, and MUST extend that boundary's contract with each new capability it uses (creating a worktree or workspace, setting a label, starting an agent, closing a workspace). The plan MUST validate each capability against the installed Herdr version (constitution VII).
- **FR-013** When Herdr is not available (Feature 004 FR-006), the actions in this slice MUST NOT be offered, and the dashboard MUST say why. Everything from Features 001–004 MUST keep working.
- **FR-014** Each action MUST record what it did, for which project and feature, and whether it succeeded, in SpecForge's local log, without agent output or secrets (constitution IV, V).

### Key Entities

- **Feature workspace**: the set for one feature: a branch, a worktree, a Herdr workspace and a label, each present or missing. A feature workspace is complete when all four exist and agree on the feature.
- **Feature number and short name**: together they form the feature's name (for example `005-export-csv`), used for the branch, the label and later the spec folder.
- **Agent configuration**: a developer-configured Herdr agent kind with optional arguments, set for all projects or per project, that Herdr starts as a coding agent. It is optional, and no default is shipped.
- **Action record**: one log entry per action, giving the action, project, feature, the parts created or removed, and the result.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** With a scratch repository and a scripted fake Herdr session, starting a feature from the dashboard takes one action, a short name and one confirmation, and produces exactly one branch, one worktree, one workspace and one label that name the same feature, in every one of 10 runs (FR-001–FR-003).
- **SC-002** In the same setup, the started feature appears in the dashboard as "not specified yet" right away, and after a spec is added it appears once with its artifact phase (FR-004, FR-005).
- **SC-003** With failures injected after each step of a start and after an interruption, running the action again leaves exactly one of each part, and the dashboard names the missing parts before the rerun (FR-009).
- **SC-004** Across all scenarios, the fake Herdr session and the scratch repository record no change outside FR-010's allowed list: no fetch, push, merge or branch deletion, no change to the main checkout, and no other workspace, pane or label touched (FR-010).
- **SC-005** "Close workspace" refuses in 100% of seeded cases with uncommitted changes, untracked files or a working or blocked agent, and never removes the main checkout or a branch (FR-008).
- **SC-006** On dogfooding with the installed Herdr, the maintainer starts at least one new feature in SpecForge itself from the dashboard, with an agent of their choice, writes its spec there, and sees it placed correctly throughout. They also open one existing feature in a workspace and close one finished workspace. They need no Herdr or Git command typed by hand. Findings are fixed or accepted as known limitations.

## Assumptions

- **Numbering**: this slice is numbered 005, not 004b, so that Feature 001's folder rule recognises it. VISION.md's later slices shift by one (Human Inbox 006, Evidence Hooks 007), and this slice updates VISION.md to match.
- **The spec itself is written with Spec Kit**: SpecForge creates the branch, worktree, workspace and label, reserves the feature's number and name, and sets Spec Kit's current feature in the new worktree (FR-003). It does not write `spec.md` or run Spec Kit commands. Spec Kit's later commands read the current feature, but the installed `/speckit-specify` picks its own folder name unless it is given one. The plan validates this against Spec Kit 1.4.0 and states how the specify step is made to use the reserved name (for example the hint SpecForge shows, or the agent's start-up text).
- **Worktree location** defaults to a folder next to the project (`<parent>/<repo>.worktrees/<feature name>`). It is configurable, shown in the confirmation, and never inside another checkout (plan research R6). Herdr's own default under `~/.herdr/worktrees` is not used.
- **Herdr 0.9.5** stays the reference version. The research note lists `worktree.create` (with `branch`, `base`, `label`, `workspace_id`, `focus`), `workspace.report_metadata` and `agent.start` as available. The plan validates them and decides whether Herdr or Git creates the worktree.
- **Agent lifecycle** in this slice is starting an agent and refusing to close a workspace while an agent is busy. Stopping, restarting, prompting or answering agents belongs to the inbox slice.
- **One workspace per feature** is the rule for workspaces created by SpecForge. Workspaces made by hand are observed as in Feature 004 and are never changed or closed by SpecForge unless they carry the feature's label and the developer acts on that feature.
- **Out of scope**: merging, pull requests, pushing, the UI colour pass (dogfooding finding F1 from 004), a Herdr plugin manifest, and labelling with phase.
- Acceptance runs on Neovim 0.12.2 and macOS with the installed Herdr. Tests use scratch repositories and an isolated Herdr session, never the maintainer's real session. Testing follows the lean two-review budget (constitution VI).

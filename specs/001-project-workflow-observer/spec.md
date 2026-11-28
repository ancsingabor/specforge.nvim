# Feature Specification: Project Discovery & Workflow Observer

**Feature** 001 · **Created** 2026-11-28 · **Status** Clarified for planning

**Input** [Feature 001 prompt](../../FEATURE_001_SPECIFY_PROMPT.md)

## Clarifications

### Session 2026-11-28

- Q: Which project layouts should discovery recognize? → A: The standard layout used by SpecForge, initialized with Spec Kit 1.4.0. Matching layouts qualify regardless of version.
- Q: What phase is shown when a spec and task list exist but the plan is missing? → A: Phase unknown. Explain the missing plan and keep both available files accessible.
- Q: How should separate worktrees of one Git repository appear? → A: Show one project entry per worktree, with its folder path and local features.
- Q: Which folders does manual refresh check? → A: All registered projects and their features. Run discovery separately to find new projects.
- Q: How deep should discovery search? → A: Check each approved root and descend at any depth, stopping at each recognized project.

### Session 2026-11-28 (second round)

- Q: What phase label applies when files appear in the expected order? → A: Show the latest file observed: Spec present, Plan present or Task list present.
- Q: What phase applies to a readable spec and an empty plan? → A: Phase unknown, with the reason “Plan is empty”.
- Q: Does age alone mark a successful observation as outdated? → A: No. Keep its observation time visible. If refresh fails, mark any retained observation outdated.
- Q: Which Neovim version is the acceptance baseline? → A: Test Feature 001 on Neovim 0.12.2. The oldest supported version is unspecified.
- Q: How are discovery and refresh time limits set? → A: Measure both on the developer’s Mac in the approved workspace, record its size, and agree on separate limits before feature acceptance.

### Session 2026-11-28 (third round)

- Q: What phase applies when the files fit none of the three known labels? → A: Show “Phase unknown” and name the reason, including when no phase files exist.
- Q: When does the dashboard refresh automatically? → A: Once on every opening, for all registered projects. While it stays open, refresh only on request.

## User Scenarios & Testing

### User Story 1 - See registered projects together (P1)

A developer registers a known repository or selects a directory to discover projects.

1. Given one registered project and a second supported project under an approved root, when the developer runs discovery, both appear by name in one Neovim dashboard.
2. Given two approved paths to the same project, when both are registered, the dashboard lists it once.
3. Given a root containing a symlink cycle and a link outside the approved roots, discovery finishes without inspecting the external target.
4. Given an approved root containing `client/app` and `client/app/example`, both valid projects, discovery lists `client/app` and skips its contents. If the approved root itself is a project, discovery lists it and stops there.

### User Story 2 - Inspect a feature and open its source (P1)

A developer checks what exists for a feature without switching repositories.

1. Given a project with two features at different phases, when selected, it lists both features with their own artifacts and inferred phases, including the feature outside the current branch selection.
2. Given a project constitution and two feature specs, the constitution appears at project level. Selecting a feature spec with the keyboard opens that exact file in Neovim.
3. Given two registered worktrees containing different copies of a feature spec, each entry shows its own folder path. Opening the spec from either entry opens the copy in that worktree.
4. Given a tasks file and no live observation, the dashboard shows agent status as unavailable.

### User Story 3 - Refresh and see what is uncertain (P1)

A developer refreshes after local changes to see which observations are still current.

1. Given artifact changes in two registered projects and a new repository under an approved root, the displayed observations stay unchanged while the dashboard remains open until one manual refresh updates both registered projects and their observation times. The new repository appears only after discovery or explicit registration.
2. Given a missing expected artifact, an empty artifact or conflicting phase evidence, the dashboard identifies the missing, incomplete or ambiguous information respectively. A phase that cannot be determined is shown as unknown.
3. Given a spec and task list with no plan, the dashboard shows “Phase unknown” and explains that the plan is missing. Both files can still be opened.
4. Given a readable spec and an empty plan, the phase is “Phase unknown” and the reason is “Plan is empty”.
5. Given a previously observed project that becomes unreadable, refresh explains the error. Any retained observation shows its original time and is marked outdated. Other projects remain usable.

### User Story 4 - Recover and maintain the registry (P2)

Given two registered projects, restarting Neovim restores both. Opening the dashboard then refreshes both and shows any artifact changes made while it was closed. After the developer removes one and restarts again, only the retained project is registered and both repositories remain intact.

### Edge Cases

- An explicitly selected repository with an unsupported layout receives a local explanation.
- A recognized project with no discoverable features shows an empty feature list.
- If an artifact disappears before it is opened, the dashboard identifies the unavailable file and allows continued navigation.

## Requirements

### Functional Requirements

- **FR-001** The developer MUST be able to register a project directly and discover projects within explicitly approved roots. Discovery MUST check each approved root and descend without a depth limit until it finds a project, then skip that project’s descendants and continue with sibling folders. Discovery MUST stay inside those roots, including when resolving symlinks, and terminate on cycles. No default home-directory scan is permitted.
- **FR-002** Discovery MUST recognize projects by the standard layout used by SpecForge (initialized with Spec Kit 1.4.0), regardless of the reported version. It MUST list each canonical project path once. Separate registered worktrees of the same repository MUST appear as separate entries, each showing its folder path and only its local features.
- **FR-003** The dashboard MUST show each registered project by name and each discoverable feature by identity, including inactive features present in the inspected workspace. It MUST distinguish project-level constitution from feature-level artifacts.
- **FR-004** Each feature MUST show available and missing expected artifacts, inferred phase or unknown, and last observation time. If none of the three known phase labels applies, the dashboard MUST show “Phase unknown” and name the reason. Elapsed time alone MUST NOT mark an observation outdated. If refresh fails, any retained observation MUST show its original time and be marked outdated. Incomplete, conflicting and outdated observations MUST be identifiable with a reason.
- **FR-005** Agent execution status MUST appear separately as unavailable. Artifacts MUST never establish that an agent is running, blocked or finished.
- **FR-006** Keyboard controls MUST support project and feature selection, opening the original artifact in Neovim, and manual refresh of all registered projects and their features. Every opening of the dashboard MUST refresh all registered projects once. While it remains open, further refreshes MUST occur only on request. Discovery of new projects MUST be a separate action.
- **FR-007** Unsupported layouts, inaccessible paths and open failures MUST identify the affected item and leave other projects usable.
- **FR-008** Registration and removal MUST persist across restarts. All observer operations MUST work offline without an LLM and leave repository contents unchanged.

For FR-004, files in the table are readable and complete unless otherwise stated.

| Files observed | Phase label |
| --- | --- |
| Spec only | Spec present |
| Spec and plan only | Plan present |
| Spec, plan and task list | Task list present |
| Spec and empty plan | Phase unknown — Plan is empty |
| Spec and task list, missing plan | Phase unknown — Plan is missing |
| Plan only | Phase unknown — Spec is missing |
| Spec, plan and empty task list | Phase unknown — Task list is empty |
| No phase files | Phase unknown — No phase files |

### Key Entities

- **Registry entry** — a registered local project identified by its canonical path.
- **Feature observation** — a feature's identity, artifacts, inferred phase, uncertainty and observation time within one project.

## Success Criteria

### Measurable Outcomes

- **SC-001** Across representative projects using the SpecForge layout, every expected project appears once and every discoverable feature matches its expected artifact inventory, including inactive features (FR-001–004).
- **SC-002** Using only the keyboard and one dashboard, a developer can identify a missing artifact, open each available source and see an external change after refresh (FR-003, FR-004, FR-006).
- **SC-003** Across missing, incomplete, conflicting (spec and task list present with no plan), stale and unreadable fixtures, every affected item shows the expected uncertainty or error. No fixture produces a false execution claim or prevents inspection of a healthy project (FR-004, FR-005, FR-007).
- **SC-004** In an offline session, registration survives restart, removal survives a second restart, and each observer operation across all four stories preserves the repository file inventory and bytes recorded immediately before that operation (FR-008).
- **SC-005** During dogfooding on the developer’s Mac, record the approved workspace’s folder, project and feature counts. Measure discovery and manual refresh separately. Before accepting the feature, agree on a limit for each operation and verify that both meet their limits in that workspace (FR-001, FR-006).

## Assumptions

- Agent control, live events, translation, summaries, approvals, remote tests and independent implementation verification belong to later slices.
- Use representative supported and failure fixtures for acceptance. Exercise the observer on SpecForge itself. Run the acceptance scenarios on Neovim 0.12.2. This release leaves the oldest supported version unspecified.

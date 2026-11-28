# Feature 001 — Project Discovery & Workflow Observer

Use this input with `/speckit.specify` after establishing the constitution. Read `VISION.md` and the generated constitution. Specify user behavior and acceptance criteria, not implementation details. Follow the installed Spec Kit templates.

## Goal
A developer can open a Neovim dashboard and understand the current Spec Kit artifact state of multiple local projects without opening each repository or agent terminal.

## User stories
- P1: Register local project roots and discover existing Spec Kit repositories within approved directories. See all registered projects in one dashboard.
- P1: Select a project and inspect its discovered features, available artifacts and inferred workflow progress. Open the original artifact in Neovim.
- P1: Refresh the dashboard after artifact changes and distinguish missing, incomplete, ambiguous and outdated information from confirmed facts.
- P2: Reopen Neovim and recover the registered project list. Remove a project from the registry without deleting repository files.

## Functional requirements
- Support explicit registration and bounded discovery under user-selected roots. Do not scan the entire home directory by default.
- Identify Spec Kit projects using supported version-specific markers. Deduplicate canonical paths and handle inaccessible directories, symlinks and unsupported layouts safely.
- Discover multiple features per project, including inactive features. Do not assume the current branch represents all features.
- Display project name, feature identity, available artifacts, inferred phase or unknown state, and last observation time. Separate project-level constitution from feature-level artifacts.
- Distinguish artifact-derived progress from actual execution status. In this observer-only release, live agent status is unavailable unless explicitly observed; do not claim an agent is running, blocked or finished from file presence alone.
- Provide keyboard navigation, manual refresh and direct opening of original artifacts. Surface errors per project without breaking the whole dashboard.
- Preserve registry across restarts. Read project artifacts without modifying them. No network access or LLM calls are required for this feature.

## Acceptance scenarios
- Given two valid projects with different feature artifacts, both appear with their own progress and can be inspected independently.
- Given a project with multiple features, each appears separately.
- Given a missing or ambiguous artifact, the dashboard shows uncertainty rather than claiming completion.
- Given an unsupported or unreadable repository, the dashboard explains the issue and other projects remain usable.
- Given a newly created or changed artifact, refreshing reflects the change.
- Given a restart, registered projects remain available.
- Given a selected artifact, opening it displays the original file; observation never changes repository contents.
- Given duplicate registration paths, the project is not duplicated.

## Success criteria
A developer can identify which artifact is available or missing for each discovered feature from one view, navigate to its source, and recover the registry after restart. Acceptance tests use representative fixtures for supported Spec Kit layouts and failure cases. Establish measurable performance targets during clarification rather than inventing unsupported benchmarks.

## Out of scope
Agent control, live agent event integration, translation, summarization, approval automation, GitHub Actions, Docker, Supabase and verification. These belong to later slices.

## Clarification candidates
Supported Spec Kit versions and layouts; discovery depth and worktree handling; exact phase inference rules; refresh behavior; minimum supported Neovim version; performance targets. Validate real fixtures before finalizing assumptions.

Generate the feature specification only. Do not implement or start planning. Keep requirements concise, testable and traceable; mark unresolved product decisions for clarification.

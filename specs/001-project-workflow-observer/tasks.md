# Tasks: Project Discovery & Workflow Observer

Implement against [spec.md](spec.md), [plan.md](plan.md), [data-model.md](data-model.md), the [keyboard contract](contracts/dashboard.md) and the [reader contract](contracts/layout.md). Paths in tasks are relative to the repository root. Run acceptance cases with Neovim 0.12.2 on macOS. A [P] task may run alongside its listed partner once their prerequisites are complete.

## Phase 1 — Setup

- [X] T001 Register the lazy-loaded `:SpecForge` command in `plugin/specforge.lua`, delegating dashboard opening to the Lua module.
- [X] T002 [P] Set up `tests/observer.lua` as a headless runner with isolated temporary editor state, fixture directories, assertion reporting, cleanup and nonzero exit on failure.

## Phase 2 — Shared foundations

- [X] T003 [P] In `lua/specforge/observer.lua`, implement canonical path resolution, path-component containment, regular-file checks and per-path errors. Use these checks at traversal, read and open boundaries; handle broken links and reject escapes and special files. On refresh, reopening and source opening, reject a stored checkout path that now resolves elsewhere before enumerating or reading the new target.
- [X] T004 [P] In `lua/specforge/dashboard.lua`, implement opening, focusing and closing the read-only scratch dashboard, buffer-local key hints, j/k row navigation, empty state and q. Keep stable row identities for later selection and updates.

## Phase 3 — US1: See registered projects together (P1, MVP)

**Independent check:** Register one checkout and discover another under an approved root. Both appear once, with distinct paths. A cycle terminates, an external link stays unvisited and a project nested inside another project is skipped.

- [X] T005 [P] [US1] In `tests/observer.lua`, exercise direct registration and discovery from the command and key bindings. Cover matching layouts with differing versions, root-as-project, nested folders, aliases, overlapping roots, worktrees, symlink cycles, escaping links, unreadable and unsupported paths (FR-001–003, FR-007).
- [X] T006 [P] [US1] In `lua/specforge/registry.lua`, persist one versioned membership record per canonical checkout under `stdpath('state')/specforge/projects/<sha256-of-canonical-path>.json`. “Each record contains its path and schema version.” Validate key and record, ignore temporary entries, report corrupt entries individually and publish idempotent adds by same-directory temporary file and atomic rename.
- [X] T007 [P] [US1] In `lua/specforge/observer.lua`, recognize the readable .specify directory marker and walk the explicitly approved canonical root with a bounded asynchronous queue, visited paths and no depth limit. Stop below recognized projects and continue siblings on error. Never execute repository scripts.
- [X] T008 [US1] In `lua/specforge/dashboard.lua`, wire a to validate/register one checkout and d to display the resolved root for approval before discovery. Handle cancellation, list each registered path and display errors beside the affected item. Run T005 and verify the MVP checkpoint.

## Phase 4 — US2: Inspect features and open originals (P1)

**Independent check:** In a seeded checkout with two features, expand both and open each spec from the keyboard. With two worktrees, each selection opens the original from the chosen worktree.

- [X] T009 [P] [US2] In `tests/observer.lua`, cover sequential and timestamp feature directories, inactive and empty features, supporting documents, project constitution, every FR-004 table row (including the SC-003 conflicting fixture: spec and task list present, plan missing; verify the missing-plan reason and open both files), unavailable execution status and exact source selection across worktrees (FR-003–006).
- [X] T010 [P] [US2] In `lua/specforge/observer.lua`, enumerate the project constitution and immediate supported feature directories, independent of branch or active pointer. Inventory phase and supporting artifacts per the reader contract. Key each feature by checkout and directory, classify empty/whitespace, unreadable and conflicting evidence, apply the phase table and return reasons and observation times.
- [X] T011 [US2] In `lua/specforge/dashboard.lua`, expand project and feature rows with Enter. Show inventory, inferred phase, reason, time, and separate unavailable execution status; explain empty lists. Populate newly registered rows from their checkout.
- [X] T012 [US2] In `lua/specforge/dashboard.lua`, revalidate the selected source in its owning checkout, then open its literal path read-only in another window. Preserve modified buffers, suppress source-load modelines, repository autocommands and swap creation. Handle an unsafe or vanished target locally. Verify the keyboard flow in T009.

## Phase 5 — US3: Refresh and explain uncertainty (P1)

**Independent check:** Seed two registered projects, edit files and compare opening, focusing and manual refresh. Make one project unreadable; its retained observation keeps its time and shows an outdated reason while the other updates.

- [X] T013 [P] [US3] In `tests/observer.lua`, exercise open, focus, close/reopen and r across two projects, including additions, edits, deletions, a newly created unregistered project, failed first read, failed later read and late callbacks. Move a registered fixture checkout and replace its former path with a link outside the approved root. On refresh and reopening, verify that the redirected checkout shows an error, its target receives no directory or file reads, and a healthy checkout updates. Verify timestamps, per-item errors, stable navigation and absence of implicit discovery (FR-004–007).
- [X] T014 [P] [US3] In `lua/specforge/observer.lua`, return scoped read results that distinguish confirmed absence, partial failure and complete failure; timestamp successful reads. Preserve successful sibling results when one path fails.
- [X] T015 [US3] In `lua/specforge/dashboard.lua`, refresh all registered checkouts once per opening and on r. Keep focus and idle events passive. On failure preserve prior data/time as outdated or show unavailable on first failure. Track refresh generation and membership before publishing; discard superseded results and invalidate on close. Run T013.

## Phase 6 — US4: Recover and maintain the registry (P2)

**Independent check:** Restart with two registered checkouts. Remove one, restart again and verify only the other remains. Compare repository inventory and bytes immediately before and after each observer operation.

- [X] T016 [P] [US4] In `tests/observer.lua`, use successive editor sessions sharing isolated state to verify restoration, corrupt/temporary records, removal of missing checkouts, concurrent unrelated updates, removal during refresh and read-only repository contents (FR-008). For SC-004, snapshot each checkout after deliberate fixture edits and immediately before each observer operation; compare inventory and bytes after the operation finishes.
- [X] T017 [P] [US4] In `lua/specforge/registry.lua`, remove membership by its stored canonical identity, including after checkout disappearance. “Removal unlinks only the exact membership record.” Preserve other sessions’ entries and make repeated removal idempotent.
- [X] T018 [US4] In `lua/specforge/dashboard.lua`, reload membership before each opening refresh and wire x to remove the selected project, clear its observations and prevent in-flight results from restoring it. Surface persistence failures and keep the registry view consistent. Run T016.

## Phase 7 — Cross-cutting verification

- [ ] T019 Run `nvim --headless --clean -l tests/observer.lua` from a clean tested revision. Independently verify the source boundary with a path containing Ex metacharacters, an escaping link, an untrusted modeline and an already modified buffer. Record revision, FR-001–008 coverage, failures and missing evidence against `specs/001-project-workflow-observer/quickstart.md`.
- [ ] T020 Follow `specs/001-project-workflow-observer/quickstart.md` to dogfood SpecForge and a second disposable checkout offline. Record SC-001–005 outcomes, workspace folder/project/feature counts and separate discovery and refresh timings on the developer’s Mac. Agree on limits, repeat on the same workspace, and obtain independent verification before acceptance.

## Dependencies and parallel execution

Setup T001 and T002 can run together. Then T003 and T004 can run together. Complete both foundations before starting story work.

| Story | Prerequisite and parallel example | Integration point |
| --- | --- | --- |
| US1 | After foundations, T005, T006 and T007 touch separate files | T008 joins all three |
| US2 | After US1, T009 and T010 can proceed together | T011 then T012 |
| US3 | After US2, T013 and T014 can proceed together | T015 |
| US4 | After US1, T016 and T017 can proceed together once the shared test file is free | Finish T018 after T015 for the removal-during-refresh check |

## Implementation strategy

Deliver setup, foundations and US1 (T001–T008) as the first usable project list. Add inspection, refresh and restart/removal in story order. Run each independent check before moving on. After all four stories pass, use T019–T020 for release evidence.

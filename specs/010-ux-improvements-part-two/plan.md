# Implementation Plan: UX Improvements, Part Two — Project Tree

**Feature** 010-ux-improvements-part-two · **Date** 2026-12-09 · [Specification](spec.md)

## Summary

This slice regroups the dashboard and summarises its agents. It adds no action, and it does not change agent placement, the inbox, the judge or the audit trail.

- **Tree (FR-001–FR-006):** registered folders are grouped at render time by the Git common directory that 005's `read_repo` already returns. The main checkout is the project row, and registered linked worktrees are nested under it. Git is now read on every refresh, even without Herdr (R1, R2).
- **Worktree features (FR-004):** this is a display filter over the existing observation. A worktree lists its own feature, the features its branch changed (from the fork point, including uncommitted and untracked files: three new read-only Git calls), and any feature an agent is placed on there. The last rule is a spec correction, so that no agent disappears (R3).
- **Missing worktrees (FR-007, FR-008):** a missing registered folder is placed under its project from Git's `prunable` record, or from a small new layout cache of the last observation. It shows the `x` hint, and the `git worktree prune` hint when Git still lists it (R4).
- **Roll-up (FR-009–FR-012):** project and worktree rows and the header count agents by state. An agent with an open 007 waiting item counts as `waiting`. Only the blocked, waiting and working counts are styled (R5; working added at dogfooding).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2 on macOS. Bundled APIs only. No new dependency. |
| Git | 2.54.0. Read-only. Three new calls per registered linked worktree (`merge-base`, `diff --name-only`, `ls-files --others`). `worktree list --porcelain` is parsed further. 005's options are kept: `core.fsmonitor=false`, `GIT_OPTIONAL_LOCKS=0`, 5 s timeout. |
| Herdr | 0.9.5, protocol 22. No new method. The snapshot's `workspaces[].worktree.checkout_path` is used for the worktree row (as `workspaces.status` already does). |
| Spec Kit | Unchanged. Reads `specs/` and `.specify/feature.json` as today. |
| Storage | New: the layout cache `stdpath('state')/specforge/layout/v1.json` (paths and branches only). |
| Validation | P1–P5 in existing suites, and dogfooding ([validation guide](quickstart.md)) |
| Performance | Each registered folder: 5 Git calls today, plus 3 for a linked worktree. They run in parallel with today's observer reads. With 10 worktrees, that is about 80 short local Git calls per refresh. Rendering stays one pass. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. No artifact is written. | Unchanged. The tree only filters what the observer read, and every artifact still opens its own copy. |
| II — local-first | Pass | Local Git and Herdr reads only. |
| III — deterministic coordination | Pass | The grouping is a pure function of the registry, Git reads and the snapshot. Agent rows and roll-ups keep 004's uncertain rule (FR-012). Placement is unchanged (R3). |
| IV — bounded autonomy | Pass | No new action. `x` keeps its confirmation. SpecForge shows `git worktree prune` but never runs it. |
| V — isolation and security | Pass | Git runs only from registered folders, as 005's `read_repo` does. An unregistered main checkout is named, but its files are not read (no feature list). Git output (paths, branches) is untrusted and sanitized. The cache holds no content or secrets and lives outside every checkout. Tests use scratch repositories and an isolated `HOME`. |
| VI — evidence-based completion | Pass | P1–P5 and dogfooding cover every FR and SC. At most two reviews. |
| VII — replaceable integrations | Pass | Git and Herdr are used through their published interfaces. New store: the layout cache, justified by FR-007 (a worktree removed with `git worktree remove` leaves no Git record, so only SpecForge's last observation knows its project, R4). One new module, `layout.lua`, for that cache only. The grouping lives in `dashboard.lua`, next to `build()`. |
| VIII — incremental delivery | Pass | Changes stay within `dashboard.lua` and `workspaces.lua`, plus one small store. Dogfooded on SpecForge itself. |

There are no violations, so Complexity Tracking is omitted.

**Spec corrections made at planning** (recorded in spec.md):
- FR-004 gains rule (c), "has agents" (R3).
- FR-009 defines "waiting" as an agent with an open 007 waiting item (R5).
- The bare-repository edge case keeps 005's refusal: such folders stay flat entries with the reason (R2).

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Tree contract](contracts/dashboard-tree.md) · [Validation guide](quickstart.md)

### Source code (repository root)

- **`lua/specforge/workspaces.lua`:**
  - `parse_worktrees` reads `HEAD`, `detached` and `prunable`;
  - `read_repo_co` adds `repo.self.changed` (or `changed_error`) for a registered linked worktree (R3);
  - it exports `home_short` as today, plus a small `changed_features(paths)` helper, so the tests can check the mapping from paths to feature ids.
- **`lua/specforge/dashboard.lua`:**
  - `read_repo` without the Herdr guard, so `refresh_one` always reads Git (R1);
  - `tree()` builds projects, worktrees, missing rows and flat entries from `S.order`, `S.repos` and the cache (R2, R4);
  - `rollup(paths)` (R5);
  - `herdr_line()` with the state breakdown;
  - `build()` renders the tree as in the [contract](contracts/dashboard-tree.md), with features at the new depths;
  - `M.new_feature` accepts `worktree` rows and the synthetic row's `repo_path`;
  - `remove_selected` handles `missing` rows and refuses the synthetic row;
  - the cache is read on open and written after reads.
- **`lua/specforge/layout.lua`** (new, about 60 lines): `load()` and `update(entries, registered)`, with the atomic write and validation. It is a separate file so the registry stays as it is. It follows `registry.lua`'s write pattern.
- **`tests/workspaces.lua`** (P1, P2, P5), **`tests/agents.lua`** (P3, P4). Existing checks are updated where they expect worktrees at the top level.
- **`VISION.md`:** Project Tree becomes 010, and "Evidence Hooks & Completion Gate" becomes 011 (FR-017).
- **Docs:** the tree layout and the cache are documented in this slice's contract and data model, and in code comments.

### Order

1. `parse_worktrees` additions, the changed features in `read_repo_co`, and Git without the Herdr guard (R1, R3).
2. `tree()` and the build of project, worktree and flat rows, plus key handling (R2, R6), then P1 and P5, with the existing tests updated.
3. The layout cache, missing rows and `x` (R4), then P2.
4. Roll-up, header and marks (R5), then P3 and P4.
5. `VISION.md`, then the offline suite.
6. Dogfooding (SC-001, SC-002, SC-005), then Review 1 and Review 2.

# Data Model: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · [Specification](spec.md) · [Research](research.md)

No stored format changes. The registry record, the layout cache and the `actions.jsonl` record shape stay as they are; this slice adds one action name and two step names. Everything else is in-memory, per dashboard.

## Unregistered worktree (in memory, per refresh)

A linked worktree of a registered project that has no registry record and holds at least one own feature (research R1, R2).

| Field | Source | Rule |
| --- | --- | --- |
| `path` | `repo.worktrees[i].path` (canonical) | Not in `S.members`; not `repo.main_checkout`; not `bare`; not `prunable`; folder exists (`fs_stat`). |
| `branch` | `repo.worktrees[i].branch` | May be nil (detached HEAD). |
| `current` | `.specify/feature.json` → `specs/<id>` | Read only inside the worktree (boundary check), at most 64 KiB; nil when missing or invalid. |
| `own` | `branch` if it is a feature folder name, plus `current`'s id if it is one | Distinct ids, sorted. Empty → the worktree is not listed. |
| `main` | `repo.main_checkout` | The project the row is listed under. |

Shown as a row `kind = 'unregistered'`: `<name>  (not registered) · N feature(s)`, where `<name>` is the folder name. The display name follows `a`'s rule. Style `SpecForgeUnregistered`, default link `SpecForgeDim`. It cannot be expanded (FR-001a).

**Lifecycle.** Derived on every refresh from `S.repos` (already read by 010) and the own-feature read. It disappears when the worktree is registered (it becomes a normal worktree row), removed by Git, pruned, or loses its own features. No state is kept between refreshes.

## Own-feature count of a project (FR-007)

`N = |⋃ own(w)|` over the project's registered linked worktrees and its unregistered worktrees, with `own(w)` as above. Registered worktrees use their `branch` and the `current` that `read_repo_co` already reads for them. When the main checkout has no features and N > 0, its line reads `No features here; N in worktrees below.`

## First pane decision (in memory, per `A`)

Computed inside the `start_agent` action from a fresh snapshot, `pane.process_info` and `pane.read` (research R5).

| Field | Source |
| --- | --- |
| `pane_id` | the only pane of the workspace's lowest-numbered tab |
| `checks` | `single_pane`, `no_agent`, `no_command`, `nothing_typed`: each `true`, `false` or `unknown` |
| `reuse` | `true` only if all four are `true` |
| `reason` | the first check that is not `true`, as text, for the log and the message |

## Action log additions (`actions.jsonl`, 005 shape)

| `action` | `authorized_by` | Steps | When |
| --- | --- | --- | --- |
| `register` (new) | `developer: confirmed dialog` | one `register` step per path, each `ok` or with `error` | `a` on a dimmed row, `D` |
| `register` | `none`, `result = "cancelled"` | none | the confirmation was declined |
| `start_agent` (existing) | `developer: confirmed dialog` | without a workspace: `worktree` or `workspace`, `register`, `label`, `agent`, `focus`. With a workspace: `first_pane`, then `tab` (only when not reused), `agent` | `A` |

`first_pane` (new step): `ok = true` always (it decides, it does not fail); `skipped = "first pane not empty: <reason>"` when a tab is added. A failing read inside it counts as `unknown`, so a tab is used.

## State transitions of a feature under `A`

```text
no workspace ──A, confirm──▶ workspace + agent in first pane
                     └─ agent fails ──▶ workspace, idle first pane (kept, FR-016a)
workspace, idle empty first pane ──A, confirm──▶ agent in first pane
workspace, first pane busy/unknown ──A, confirm──▶ new tab + agent   (every further A)
```

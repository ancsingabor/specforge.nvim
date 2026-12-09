# Data Model: UX Improvements, Part Two — Project Tree (010)

Everything except the layout cache is computed in memory at render time from existing state: `S.order`, `S.projects` (001 observations), `S.repos` (005 `read_repo`), `S.agents` (004) and `inbox.items()` (006/007).

## Repository read (extended, `workspaces.read_repo`)

| Field | Rule |
| --- | --- |
| `common_dir`, `main_checkout`, `branches`, `base_default`, `numbering` | unchanged (005) |
| `worktrees[]` | `{ path, branch?, current?, bare? }` plus, *new*, `head` (commit), `detached` (true when no branch), and `prunable` (true when Git says its folder is gone) |
| `self` | *new*, only when the read folder is a registered **linked** worktree: `{ changed = { <feature id>… } }` or `{ changed_error = <short reason> }` (research R3) |

## Project (render-time group)

| Field | Rule |
| --- | --- |
| `key` | `repo.common_dir` |
| `main` | `repo.main_checkout` |
| `main_registered` | whether `main` is in `S.order`. If not, a synthetic project row is shown (R2.4). |
| `worktrees[]` | registered top folders of linked worktrees with this `key`, sorted by path |
| `missing[]` | missing registered folders placed in this project (R4) |

Folders with no usable repository read (not Git, bare, unreadable, not yet read, or inside a checkout without being its top folder) are **flat entries**, shown as today.

## Worktree view (render-time)

| Field | Rule |
| --- | --- |
| `path` | the registered folder |
| `branch` | `w.branch`, or `detached` |
| `workspace` | the Herdr workspace whose `worktree.checkout_path` is `path` (same rule as `workspaces.status`). Shown only while Herdr is live. |
| `features` | the observation's features filtered by own, changed or has agents (R3). Changed-only features carry the mark `changed on this branch`. |

## Missing worktree

| Field | Rule |
| --- | --- |
| `path` | the registered folder that `fs_stat` cannot find |
| `project` | from Git's record (`prunable` entry), else the layout cache, else none (top level) |
| `branch` | from Git's record or the cache, when known |
| `git_record` | true when Git still lists it, which adds the prune hint |

## Layout cache (new, persisted)

`stdpath('state')/specforge/layout/v1.json`, which is never inside a checkout:

```json
{ "schema_version": 1, "entries": { "<registered path>": { "common_dir": "…", "main_checkout": "…", "branch": "…" } } }
```

- It is written atomically (temp file and rename), only when a successful read changes an entry. On the same write, entries for unregistered paths are dropped.
- It is read once when the dashboard opens. If the file is unreadable or invalid, it is treated as empty and the dashboard says nothing about it: it only affects where a missing folder is shown.
- It holds paths and branch names only: no file contents, agent output or secrets (constitution V).

## Agent roll-up (render-time)

`{ total, by_state = { blocked, waiting, working, idle, done, starting, unknown, ended } }` for a checkout, a project, or the whole dashboard (all checkouts plus outside agents, matching today's total). Each agent is counted once: as `waiting` if it has an open waiting inbox item, otherwise as its Herdr state (research R5). There is no roll-up while Herdr is not observed or the rows are uncertain.

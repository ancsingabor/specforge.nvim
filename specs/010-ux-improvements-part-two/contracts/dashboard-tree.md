# Contract: Dashboard project tree (010)

This contract extends 001's dashboard contract and 005's dashboard lines. Text in `<…>` is sanitized and shortened (004 FR-009). Indents are in spaces. Lines not listed here are unchanged.

## Header

The Herdr line, while live and certain:

```
Herdr <version> · live · <N> agent[s][: <count> <state>, …][ · <M> outside registered projects]
```

- The counts are in the order blocked, waiting, working, idle, done, starting, unknown, ended. Zero counts are left out (research R5).
- `<N>` is today's total (`S.agents.total`), outside agents included. The counts cover the same agents, so they add up to `<N>`. `<M>` is today's outside count (analysis I2).
- When N is 0: `… · live · 0 agents`.
- Uncertain, connecting, unavailable and incompatible: unchanged (no counts).
- Live, but agents not yet re-read after reconnecting (004 FR-005): `… · live · <N> agent[s]: uncertain`, with no counts (Review 1 N1).

## Project row (main checkout), depth 0

```
▸ <name>  <main path>  <branch | detached>  <project status> · agents: <roll-up>
```

- `<roll-up>` is the sum over the main checkout, its worktrees and its missing worktrees: `<count> <state>, …` in header order, or `none`, or 008's word for a Herdr state (`connecting…`, `Herdr unavailable`, `Herdr incompatible`, `uncertain`).
- It is shown both collapsed and expanded.
- **Unregistered main checkout:** `▸ <name>  <main path>  <branch>  main checkout not registered (a to register) · agents: <roll-up>`.

Expanded, it shows the constitution, then the main checkout's features exactly as today at depth 4, then its worktree and missing rows.

## Worktree row, depth 4

```
    ▸ <folder name>  <branch | detached>  <path>  Workspace <id> "<label>" | no workspace | not observed · agents: <roll-up of this worktree>
```

Expanded (depth 8 and below):
- the worktree's listed features (research R3), each with today's feature line. Features listed only because the branch changed them add `· changed on this branch`;
- `no feature for this branch`, when none are listed;
- `changes not computed: <reason>`, when the Git diff failed;
- the worktree's "Feature unknown" agents, as today.

Artifacts, workspace and agent rows of these features keep today's text, four spaces deeper.

## Missing worktree row, depth 4 (or 0 when no project is known)

```
    ✗ <folder name>  <branch | branch unknown>  <path>  missing — x removes it from SpecForge[ · Git still lists it: run git worktree prune in <main path>][ · agents: <roll-up>]
```

## Flat entry

A folder whose repository cannot be read (not Git, bare, unreadable, or a sub-project inside a checkout) keeps today's project row. When Git failed, the row adds `· <reason>`.

## Style marks (008 styles)

| Where | Mark |
| --- | --- |
| Header, project rows, worktree rows | `<n> blocked` uses `SpecForgeAgentBlocked`, `<n> waiting` uses `SpecForgeAgentWaiting`, and `<n> working` uses `SpecForgeAgentWorking` (added at dogfooding). Other counts are not styled. |
| Missing row | none (`✗` and the word "missing" carry the meaning, 008 FR-003) |
| Feature, artifact, agent rows | unchanged |

## Rows and keys

| Row kind | id | `path` | Keys |
| --- | --- | --- | --- |
| `project` | `p:<main>` | main path (nil for the synthetic row; `repo_path` = a registered member) | `<CR>` toggles; `n` starts a feature; `x` removes the main checkout's registration (refused on the synthetic row) |
| `worktree` | `p:<path>` | worktree path | `<CR>` toggles; `n` starts a feature for the repository; `x` removes this registration |
| `missing` | `m:<path>` | missing path | `x` removes this registration; no other key acts |
| feature, artifact, workspace, agent | unchanged | own checkout | unchanged (`w`, `A`, `X`, `f`, opening artifacts) |

## Git calls (read-only)

They are added to `read_repo_co`, only for a registered linked worktree, with 005's options (`core.fsmonitor=false`, `GIT_OPTIONAL_LOCKS=0`, a 5 s timeout):

```
git merge-base HEAD <main branch | main HEAD>
git diff --name-only --no-renames <merge-base> -- specs/
git ls-files --others --exclude-standard -- specs/
```

`git worktree list --porcelain` is now also parsed for its `HEAD`, `detached` and `prunable` lines. No Git command in this slice writes to a repository, its index or its worktree records.

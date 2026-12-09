# Validation guide: UX Improvements, Part Two — Project Tree (010)

## Offline (sandboxed, as before)

```sh
tests/offline.sh
```

All six suites must pass. The new checks are P1–P5 ([research R7](research.md#r7--tests-lean)):

- `tests/workspaces.lua`:
  - P1: tree shape, with Herdr stopped and then running;
  - P2: missing worktree, with Git's record, through the cache, and at the top level, plus `x`;
  - P5: a non-Git folder stays flat.
- `tests/agents.lua`:
  - P3: roll-up counts, waiting, marks and uncertain;
  - P4: an agent on another feature in a worktree stays visible.

Existing checks change only where they expected worktrees at the top level.

## Live

`tests/herdr_live.sh` runs unchanged. This slice adds no Herdr call.

## Dogfooding (maintainer, on SpecForge itself)

Point the Neovim config at this worktree and restart Neovim. Herdr sessions persist.

1. **SC-001.** Open the dashboard. `specforge` is one entry. The `specforge.worktrees/*` folders are nested under it, each listing only its own feature (plus the features its branch changed). Features 001–009 appear once, under the main checkout.
2. **SC-002.** With agents running in two worktrees, and one of them blocked or waiting, collapse everything. Can you say where each agent is, and which needs you, from the header and the project row alone?
3. **US1-6.** Quit Herdr and reopen the dashboard. The tree has the same shape, and only the workspace and agent details say Herdr is unavailable.
4. **US3.** Remove a finished worktree's folder outside SpecForge (`rm -rf` on a scratch feature). It shows under `specforge` as missing, with the `x` hint and the `git worktree prune` hint. Press `x`.
5. **US4.** From a worktree row, open a spec (the worktree's copy opens), and press `n`, `w`, `A`, `f` and `X` on its feature. Each behaves as in 008.
6. **SC-005.** With 10 or more worktrees registered, the dashboard opens without a noticeable extra delay.

Record the findings in `verification.md`, then Review 1 and Review 2 (two at most).

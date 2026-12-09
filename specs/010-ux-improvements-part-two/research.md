# Research: UX Improvements, Part Two — Project Tree (010)

Checked against the code on `main` at 767dd39 (Feature 008 merged) and Git 2.54.0. A scratch repository confirmed the Git output used below (R3, R4).

## R1 — Read Git whether or not Herdr runs (FR-005)

**Decision.** `dashboard.lua`'s `read_repo` drops its `herdr_live()` guard. `refresh_one` reads Git for every registered folder on every refresh, and `_read_repos` still runs again when Herdr comes back. The workspace row, `gate()` and every action keep their own Herdr checks, so nothing that needs Herdr becomes available without it.

**Rationale.** `workspaces.read_repo` is already read-only. It runs `git -c core.fsmonitor=false -C <dir> …` with `GIT_OPTIONAL_LOCKS=0` and a 5 s timeout, and its calls are recorded in `M._git_calls` (005 W10). 005 guarded it only because the actions that used it needed Herdr. The tree needs the repository's common directory and worktree list, so that guard now stands in the way.

**Alternatives.** A separate Git reader for the tree was rejected: it would duplicate `read_repo_co` and its safety settings.

## R2 — Grouping (FR-001, FR-002, FR-016)

**Decision.** The tree is built at render time from `S.order` and `S.repos`:

1. A registered folder whose `repo` has an error, or is not yet read, stays a flat entry, as today (FR-016). Its row shows the reason once Git has failed.
2. Otherwise its group key is `repo.common_dir`. The group's main checkout is `repo.worktrees[1].path`, the first entry of `git worktree list`.
3. A registered folder that is a worktree's top folder (its path is in `repo.worktrees`) is nested under its main checkout. A registered folder that is only *inside* a checkout (a monorepo sub-project) stays a flat entry.
4. When the main checkout is not registered, a synthetic project row stands for it: it names the folder, says "main checkout not registered (a to register)", lists no features, and nests the registered worktrees.
5. Top-level order is unchanged: rows are sorted by the main checkout's path, and flat entries are sorted with them by their own paths. Worktrees are sorted by path under their project (FR-006).

`read_repo` already refuses bare repositories ("bare or no worktrees"). A registered worktree of a bare repository therefore stays flat with that reason, which covers the spec's "bare repository" edge case without a new code path. The spec's wording ("project entry named after the repository") is narrowed to this in data-model.md. It is a rare case, and the reason is shown.

**Rationale.** `read_repo` already returns `common_dir` and the worktree list per folder (005), so the grouping needs no new Git call. Separate clones have different common directories, so they stay apart.

**Alternatives.** Grouping by the 005 folder convention (`<repo>.worktrees/<name>`) was rejected: it fails for custom `worktree_dir` settings and for hand-made worktrees.

## R3 — Which features a worktree lists (FR-004) — spec correction

**Decision.** The feature list is a display filter. `observer.read_project` still reads every feature of every checkout, so agent placement (004 FR-002) and the inbox are unchanged (FR-013). A linked worktree row lists the features in its observation that match one of the following:

- **(a) own:** the id equals the worktree's branch, or Spec Kit's current feature (`w.current`, `specs/<id>`), or the reserved "not specified yet" entry (005 FR-004) for that branch.
- **(b) changed:** a file under `specs/<id>/` differs from the fork point. `read_repo_co` gains three Git calls, made only for a registered linked worktree:
  - `git merge-base HEAD <base>`, where `<base>` is the main checkout's branch, or its `HEAD` commit when the main checkout is detached;
  - `git diff --name-only --no-renames <merge-base> -- specs/`, which covers committed and uncommitted changes to tracked files;
  - `git ls-files --others --exclude-standard -- specs/`, which covers untracked files.

  The first path component after `specs/` gives the feature id. If any call fails, the row says "changes not computed: <reason>" and still lists (a).
- **(c) has agents:** an agent is placed on the feature in that checkout. Rule (c) needs Herdr's placement, so it applies only while agents are observed. With Herdr stopped, such a feature is listed only if (a) or (b) applies. This is FR-005's one exception (analysis I1).

Rule (c) was added at planning. Placement is per checkout and uses the full feature list, so an agent placed on another feature, for example by its pane label, would otherwise vanish from the tree. This breaks spec US1-7 and FR-013, so FR-004 now includes (c).

The main checkout lists all its features, as today. When (a), (b) and (c) are all empty, the row says "no feature for this branch".

**Rationale.** A three-dot comparison (from the fork point) keeps features added to main later out of old worktrees (spec Assumptions). The probe on the scratch repository showed the expected output: one modified tracked file in another feature, and one untracked new spec.

**Alternatives.** Changing the observer to read only some features was rejected: it would change agent placement and the inbox, which this slice must not touch.

## R4 — Missing worktrees (FR-007, FR-008)

**Decision.** A registered folder is **missing** when `uv.fs_stat(path)` finds nothing. Its project is found, in this order:

1. **Git's record:** another registered folder's `repo.worktrees` lists the path. `parse_worktrees` learns the `prunable` line, which Git prints as `prunable gitdir file points to non-existent location`, and the `HEAD` and `detached` lines. The record then gives the project and the branch.
2. **Last observation:** a small layout cache, `stdpath('state')/specforge/layout/v1.json`. It maps each registered path to `{ common_dir, main_checkout, branch }`. It is rewritten atomically (temp file and rename, as in the registry), and only when a successful read changes an entry. Entries for paths that are no longer registered are dropped on the same write.
3. **Neither:** the folder is shown at the top level, marked missing.

The missing row reads `✗ <folder> · <branch> · missing — x removes it from SpecForge`. When Git still records the worktree, it adds `· Git still lists it: run git worktree prune in <main checkout>`. SpecForge never runs that command (005 FR-010).

**Rationale.** `X` (005) unregisters the worktree when it removes it, so a missing worktree comes from removal outside SpecForge. After `rm -rf`, Git's record remains. After `git worktree remove` or a prune, it is gone, and only SpecForge's last observation knows the project. Without the cache, that case would fall back to the top level each time Neovim restarts.

**Alternatives.**
- Adding the fields to the registry record was rejected: it would change the registry schema (001) for display data.
- Guessing the project from the `<repo>.worktrees` folder name was rejected: it is wrong for custom locations.

## R5 — Agent roll-up and "waiting" (FR-009–FR-012)

**Decision.** "Waiting" is not a Herdr state (`agents.STATES` is blocked, working, idle, done, starting, unknown, ended). It is 007's inbox item kind: an idle or done agent that asked a question. The roll-up counts each agent once:

- An agent with an open **waiting** inbox item (`inbox.items()`, by `pane_id`) counts as `waiting`.
- Every other agent counts under its Herdr state.

The order is: blocked, waiting, working, idle, done, starting, unknown, ended. A checkout's agents are `S.agents.by_feature[c]` plus `S.agents.unknown[c]`. A project row sums its main checkout, its worktrees and its missing worktrees (an agent Herdr still places in a deleted folder, dogfooding 010); a missing row shows its own count when it has agents. The header counts every agent behind today's total: all registered checkouts plus `S.agents.outside_views`. So the counts add up to the total, which keeps its meaning. It also keeps "· N outside registered projects" (analysis I2). Counts with zero are left out. Only the `blocked`, `waiting` and `working` count texts (number and word) get marks, with `ui.state_group(<state>)` (008 styles). Working was added at dogfooding (FR-011). Feature and agent rows are unchanged.

When `herdr_observed()` is false, or `rows_uncertain()` is true, the rows and the header use 008's `agent_summary` words ("connecting…", "Herdr unavailable", "Herdr incompatible", "uncertain") with no counts. A checkout with no agents says "agents: none".

**Rationale.** The developer cares about "needs me", and 007 defines waiting as "needs me". Counting such an agent as idle would hide exactly what the maintainer missed in dogfooding. The spec's examples stay valid.

**Alternatives.** Showing "waiting" next to idle as an extra overlay count ("3 idle (1 waiting)") was rejected because it counts the same agent twice.

## R6 — Rows, ids and keys (FR-013)

**Decision.**
- Project and worktree rows both use the id `p:<path>`, so the expansion state, `focus_id` after `n`/`w`, and `S.expanded['p:' .. focus]` work unchanged.
- The worktree row's kind is `worktree`. `M.new_feature` accepts it next to `project`.
- The synthetic row for an unregistered main checkout has kind `project` with `path = nil` and `repo_path = <a registered member>`. `n` uses `repo_path`. `x` says "Select a registered folder to remove", as it does for a row without a path today.
- The missing row has kind `missing`, id `m:<path>` and `path = <path>`, so `x` removes only that registration (US3-4).
- Feature, artifact, workspace and agent rows keep their kinds and ids (`f:`, `a:`, `w:`). Their `path` is their own checkout, so opening an artifact, `w`, `A`, `X` and `f` act on the right copy.
- New worktree rows start collapsed: they are not in `S.expanded` until opened. Project rows keep today's default.

## R7 — Tests (lean)

The changes stay inside existing suites, with one fixture repository (maintainer preference):

- **`tests/workspaces.lua`** (it already builds scratch Git repositories):
  - **P1, tree shape with Herdr stopped:** main checkout, worktree A on `00N-a` that also edits `001`'s spec uncommitted plus an untracked file, worktree B on a non-feature branch, and a separate clone. Check the two project entries, the nesting, each list (a)/(b), the "changed on this branch" mark, and that the shape is the same once the fake Herdr runs.
  - **P2, missing worktree:** with Git's record (`rm -rf`), then without it (`git worktree prune`) through the layout cache, then with no cache (top level). Check `x` removes only the record.
  - **P5, Git failure:** a registered non-Git folder stays flat.
- **`tests/agents.lua`:** **P3, roll-up**, from a fixed snapshot: blocked, working and idle agents spread over two checkouts of one project, a waiting item, and one agent in another project. Check the header, the project and worktree row texts, that only blocked, waiting and working carry marks, and the "uncertain" wording.
- **`tests/agents.lua`:** **P4, rule (c)**: an agent labelled for another feature in a worktree is listed under that worktree.
- Existing assertions that expect worktrees as top-level rows are updated to the nested layout, and nothing else in them changes (SC-004).
- **Q-live:** none new. Herdr's interface is unchanged.

## R8 — Main checkout removed

When a main checkout's folder is gone, its `.git` folder (the common directory) is gone too. `git -C <worktree>` then fails for every linked worktree. Those worktrees take FR-016's path: flat entries with Git's reason. The spec's edge case was corrected to match. The missing main checkout itself is a missing registered folder with no other member to place it under. It is shown at the top level, marked missing, unless the layout cache places it (R4).

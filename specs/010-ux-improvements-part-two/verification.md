# Verification: UX Improvements, Part Two — Project Tree (010)

## Automated (2026-12-09)

| Suite | Result | New or changed for 010 |
| --- | --- | --- |
| `tests/offline.sh` (network denied) | 6 of 6 suites pass: observer 29, reader 54, agents 22, workspaces 19, inbox 11, waiting 13 | P1, P2, P5 (workspaces), P3, P4 (agents) |
| `tests/herdr_live.sh` (Herdr 0.9.5, isolated HOME) | ok, Q-live-001 to Q-live-008 | unchanged; no new Herdr call |

What the new checks cover:

- **P1** (US1, US4, FR-001–FR-006, FR-013, SC-003):
  - the main checkout and a separate clone are two entries;
  - worktrees A and B are nested under the main checkout;
  - A lists its own feature, plus an uncommitted and an untracked change, each marked "changed on this branch"; B says "no feature for this branch";
  - the shape and the lists are identical with Herdr stopped and running;
  - a spec opened from A is A's copy;
  - `n` on a worktree row nests the new worktree and puts the cursor in it;
  - `x` on B removes only B;
  - an unregistered main checkout gets the synthetic row, and `x` is refused on it;
  - the Git calls made are the read-only ones only (T024).
- **P2** (US3, FR-007, FR-008): the missing worktree stays under its project:
  - from Git's record, with the prune hint;
  - after `git worktree prune`, from the layout cache, without the hint;
  - with no cache, at the top level with "branch unknown";
  - it never shows as UNAVAILABLE;
  - `x` leaves Git's worktrees and branches as they were.
- **P3** (US2, FR-009–FR-012):
  - the header reads `6 agents: 1 blocked, 1 waiting, 3 working, 1 idle · 1 outside registered projects`;
  - the project, worktree and other-project rows have their roll-ups;
  - only `1 blocked`, `1 waiting` and the working count are styled (working since D1);
  - while uncertain, the row says "uncertain" and the header shows no counts.
- **P4** (FR-004 (c), FR-005 exception): a worktree lists another feature only while an agent is observed on it there. Without Herdr, the rest of the tree is unchanged.
- **P5** (FR-016): a non-Git Spec Kit folder and a sub-project inside a checkout stay flat. The non-Git folder's row names the reason.

## Implementation notes (for the reviews)

- **001's "no process without Herdr" checks.** Reading Git without Herdr (R1, FR-005) means the dashboard now runs read-only `git` while Herdr is stopped. Two observer checks guarded every process start: SC-004 and the child-session guard used by "US4: registration survives restart". Both now exempt `git` started by `specforge.workspaces`, and the pipes and spawn that `vim.system` makes for it, in the same way they already exempted the Herdr socket. 001 FR-008 itself (offline, no LLM, repository contents unchanged) still holds: the inventory checks pass.
- **Where `repo.self` is read.** The three new Git calls run only in the dashboard's read (`workspaces.read_repo`). The actions' own reads (`inspect`, `start`, `open`, `close`) do not make them, so 005's action calls are unchanged.
- **Layout cache writes.** A10 ("nothing written under the state directory") now ignores `specforge/layout/`. It also checks that no agent text reaches the state directory.
- **Existing checks updated for the nested layout** (T012):
  - observer US2 (the worktree row is nested);
  - observer US4 (a deleted checkout is now a `missing` row, `m:<path>`);
  - agents A1 (the header counts);
  - the shared `goto_row`, `project_text` and `feature_text` helpers.

## Dogfooding (maintainer, quickstart steps 1–6)

| Step | Check | Result |
| --- | --- | --- |
| 1 | SC-001: one `specforge` entry, worktrees nested, own features only | pass (maintainer): one `specforge` entry. 001–009 are listed once, under the main checkout. The worktrees `008-ux-improvements`, `010-…` and `011-…` are nested, each with its branch, path, and workspace or `no workspace` |
| 2 | SC-002: where agents are and which need you, from the collapsed rows | pass (maintainer): `sf-dogfood … agents: 1 blocked, 1 done`, then `1 waiting, 1 done` in yellow, with the header matching (`4 agents: 1 waiting, 3 done`). Before D1, so working was not yet coloured |
| 3 | US1-6: same tree with Herdr stopped | pass (maintainer: "All worked") |
| 4 | US3: removed worktree shown under `specforge` with both hints; `x` | pass (maintainer, on `sf-dogfood`): after `rm -rf`, nested `✗` row with both hints; after `git worktree prune`, still nested, from the cache, without the prune hint, and with `· agents: 1 done` (D2); `x` removed only the registration, and branch `004-tree-demo-b` is kept |
| 5 | US4: open, `n`, `w`, `A`, `f`, `X` from a worktree | pass (maintainer: "All worked") |
| 6 | SC-005: 10+ worktrees, no noticeable delay | not measured at 10 or more: 3 worktrees in `specforge` and 1 in `sf-dogfood`, with no noticeable delay |

### Findings

- **D1 (fixed):** the maintainer asked for working agents to be visible at a glance. The `<n> working` count now uses `SpecForgeAgentWorking` (008's working colour, usually blue). Yellow was not used, because it already means waiting. FR-011, the contract and P3 are updated; offline suite green. Confirmed by the maintainer after a restart: `1 working` in blue on the `sf-dogfood` row and in the header.
- **D2 (fixed):** after a worktree folder was deleted, the header said `2 done`, but the rows added up to `1 done`. Herdr still placed agent B in the deleted folder, and the project row did not count missing worktrees. Now the project row sums its missing worktrees too, and the missing row shows `· agents: <roll-up>` when it has agents. P2 checks both.
- **Not a 010 issue:** `sf-dogfood` has no Spec Kit scripts or `speckit-*` skills, so `/speckit-specify` is unknown there. Plain prompts were used instead.
- **Observed:** a question asked through Claude's menu shows as blocked (`!`), not waiting. This is correct: Herdr reports a menu as blocked.

## Independent Review 1

**Reviewer:** an independent agent. It had no access to the implementer's reasoning and judged only against the 010 documents, the constitution and the code. It ran headless with HOME and XDG folders isolated and HERDR_* unset, with no network. It did not run `herdr_live.sh`, and it left the repository unchanged. Three scratch probes: whether `git diff` writes the index, alternative Git calls, and the `tree()` state at startup.

**State reviewed:** `0deb905`, clean tree. `tests/offline.sh` exited 0: observer 29, reader 54, agents 22, workspaces 19, inbox 11, waiting 13, so 148 of 148 passed.

**Requirements:**
- Met: FR-001 to FR-004, FR-006 to FR-017, D1 and D2, plus SC-001, SC-002 and SC-004. FR-001 has a transient defect (S1).
- FR-005: **not met**. `git diff` writes the worktree's index (B1).
- SC-003: met. The unregistered-main and unreadable-Git fixtures were not also run with Herdr running.
- SC-005: partly met. It was dogfooded with 3+1 worktrees only (N4).

**Checked and holding:**
- `read_self` runs only from the dashboard read, only for registered linked worktrees, and with argv only. The actions' reads are unchanged.
- Grouping edge cases: bare repository, separate clones, sub-project, missing main checkout, detached main, and canonical symlinked paths.
- The layout cache: atomic write, validation, written only on change, paths and branches only.
- The roll-up totals add up to the header: each registered path is rendered once.
- Byte-offset marks with multibyte characters; ids and keys as in the contract; Git text sanitized.
- The guard-test exemption is sound for its purpose. Only `git` from `workspaces.lua` is exempt, and the nested spawn and pipes are covered while that synchronous call runs.

**Blockers:**
- **B1:** `workspaces.lua` `read_self`: porcelain `git diff <merge-base>` refreshes the worktree's index when a tracked file under `specs/` is stat-dirty. `GIT_OPTIONAL_LOCKS=0` does not stop it.
  - The probe changed `.git/worktrees/wt/index`.
  - This breaks FR-005's "MUST NOT change … its index", and it takes `index.lock`, so an agent's `git add` or `git commit` can fail during a refresh.
  - Fix: `git -c diff.autoRefreshIndex=false diff --numstat --no-renames <mb> -- specs/` and read the path field (stat-only files are still filtered out).
  - Test: P1 touches a committed spec in A, refreshes, then asserts that A's index bytes are unchanged and that the feature is not listed. Tighten `read_only_since`.

**Should-fix:**
- **S1:** `tree()`: when a worktree's read lands before the main checkout's, or the main checkout's read fails, a registered main checkout is shown twice. It appears once as a flat row and once as a group with `main_checkout not registered`. Both rows have the same id `p:<main>`.
  - This happens on every first open (parallel refreshes). It persists if the main checkout's Git read fails or times out.
  - Fix: `main_registered = S.members[main]`, and render a registered main checkout inside its group even when its read is unusable, skipping its flat entry.
  - Test: in P1, `S.repos[R] = nil`, render, then assert one `p:<R>` row and no "not registered" text.

**Notes / low:**
- **L1:** spec folders with non-ASCII names come out quoted (no `core.quotePath=false` / `-z`), so they are missed as "changed". Add `-c core.quotePath=false`.
- **L2:** rule (a) does an exact `w.current == 'specs/<id>'` match, so a trailing `/` in `feature_directory` fails. Strip it in `read_current`.
- **L3:** a lone registered worktree, with no other member present, goes to the top level when missing, although the cache knows its main checkout. This is FR-007's fallback; record it as a limitation.
- **L4:** `merge-base HEAD <branch>` uses the short name, which is ambiguous when a tag has the same name. Pass `refs/heads/<branch>`.
- **L5:** the guard exemption trusts any `git` from `workspaces.lua`, including writes. Nothing is hidden today. Suggest checking the subcommand against the read-only set.
- **L6:** after `x`, the header total and the row sums can differ until the next snapshot.
- **N1:** while live but stale, the header reads `… N agents: uncertain`. FR-012 holds; the contract's header section should show this form.
- **N2:** stale P3 text in this file ("only `1 blocked` and `1 waiting` are styled"), outdated since D1.
- **N3:** the reserved entry (005) now also shows without Herdr. This is consistent with FR-005, but worth a note.
- **N4:** more Git per refresh, now also without Herdr. SC-005 is not measured at 10 or more worktrees.

**Verdict:** one blocker (B1). Fix it with its regression test, and preferably S1 too, before Review 2.

**Fixes after Review 1** (2026-12-09, at the maintainer's go-ahead: B1, S1, L1, L2, L4, N1 and N2 fixed; L3, L5, L6, N3 and N4 accepted as recorded):
- **B1:** `read_self` now runs `git -c diff.autoRefreshIndex=false -c core.quotePath=false diff --numstat --no-renames <merge-base> -- specs/` and reads the path field. Git no longer refreshes the worktree's index, and a stat-dirty file is not counted as changed. P1 touches a committed spec in A and asserts that A's index hash is unchanged and that the feature is not listed. Before the fix, this check failed: the index changed. `read_only_since` now requires `diff --numstat`. Leading `-c` options are left out of the recorded Git call, so W10 and P1/P2 still see the subcommand first.
- **S1:** `tree()` takes "registered" from the registry (`S.members`) for a main checkout that exists. A registered main checkout whose Git read is pending or failed stays the group's project row, with its Git reason, and gets no flat duplicate. P1 renders with the main checkout's read missing, and then failed. It checks that there is exactly one `p:<main>` row and no "not registered" text.
- **L1:** `core.quotePath=false` on the diff and `ls-files` calls. A scratch probe detected `011-árvíz` as changed, while plain `git status` quotes it.
- **L2:** `read_current` strips a trailing `/` from `feature_directory`.
- **L4:** the fork point uses `refs/heads/<branch>`.
- **N1:** the contract's header section now shows the "live … N agents: uncertain" form.
- **N2:** the P3 text above is updated for D1.
- Runs: `tests/offline.sh` deny profile active. Observer 29, reader 54, agents 22, workspaces 19, inbox 11 and waiting 13 passed.

## Independent Review 2

**Reviewer:** an independent agent doing a confirmation-only review (constitution VI). It checked only the Review 1 fixes (`1733e39..dba0230`) and every caller they touch. It ran headless with HOME and XDG folders isolated and HERDR_* unset, with no network. It never ran the `herdr` CLI or `herdr_live.sh`, and it left the repository unchanged.

**State reviewed:** `dba0230`, clean tree. `tests/offline.sh` deny profile active: 148 of 148 passed (observer 29, reader 54, agents 22, workspaces 19, inbox 11, waiting 13). Probes in a scratch repository (Git 2.54.0):
- the B1 command on a stat-dirty spec;
- `--numstat` with a binary file, and with a tab or non-ASCII path;
- `ls-files` with a `"` in a file name.

**Fixes:**
- **B1 confirmed.** The index hash is unchanged, and the stat-dirty file is not listed. The binary `-\t-\tpath` form is parsed. The `git()` helper strips only leading `-c` pairs, and `read_only_since` and the W10 banned list still see the subcommand first.
- **S1 confirmed.** A registered main checkout with a pending or failed read is the group's single project row, with its Git reason. It has `path = main`, so `n` and `x` act on it. An unregistered main checkout still gets the synthetic row. P1 covers the `nil` and error cases.
- **L1, L2, L4, N1, N2 confirmed.**

**New findings:** none that block. Notes:
- **N5:** Git still quotes paths that contain `"`, `\`, a tab or a control character, even with `core.quotePath=false`. Such a file alone does not mark its feature as changed. Fix if wanted: `-z` on both calls.
- **N6:** the recorded Git call leaves out its `-c` values. Only P1's index-hash check guards `diff.autoRefreshIndex=false`.
- **N7 (pre-existing):** a registered main checkout that is missing from disk makes the group row say "main checkout not registered (a to register)", next to its "✗ … missing" row. The text should say "main checkout missing".

**Verdict:** accept.

## Reviews

- Review 1: recorded above (`0deb905`)
- Review 2: recorded above (`dba0230`), verdict accept

## Acceptance

**Accepted** by the maintainer on 2026-12-09, after dogfooding (T026, steps 1–5; step 6 measured with 3+1 worktrees only), Review 1 and Review 2. The final tested state is the commit that records this decision. These limitations and notes are approved:
- **Review 1 L3:** a lone registered worktree whose main checkout is not registered goes to the top level when it goes missing (FR-007's fallback).
- **Review 1 L5:** the 001 guard-test exemption trusts any `git` from `specforge.workspaces`.
- **Review 1 L6:** after `x`, the header total and the row sums can differ until the next snapshot.
- **Review 1 N3, N4:** the reserved entry now also shows without Herdr. There is more Git per refresh, also without Herdr, and SC-005 was not measured at 10 or more worktrees.
- **Review 2 N5:** spec paths that Git still quotes (`"`, `\`, tab, control characters) are not counted as changed. Follow-up: `-z`.
- **Review 2 N6:** only P1's index-hash check guards `diff.autoRefreshIndex=false`.
- **Review 2 N7:** a registered main checkout missing from disk shows "main checkout not registered (a to register)". Follow-up: say "main checkout missing".

VISION.md now lists 010 as done. No third review.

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
  - only `1 blocked` and `1 waiting` are styled;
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

## Reviews

- Review 1: pending
- Review 2: pending

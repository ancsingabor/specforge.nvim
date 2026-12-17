# Verification: Find the Project from the Focused Pane's Folder (015)

**Status:** automated checks pass. Dogfooding (T017), Review 1 and Review 2 (T018) and the maintainer's acceptance are still open.

**Tested commit:** `d4f6c09`, run on a fresh clone of that commit on 2026-12-17 (T016). Herdr 0.9.5, Neovim 0.12.2, macOS. The same suites also passed in the worktree before the commit.

| Suite | Result |
| --- | --- |
| `sh tests/offline.sh` | exit 0, no `not ok`. No suite changed, because the Lua core is unchanged. |
| `sh tests/herdr_live.sh` | Q-live-005, 006, 007, 008, 012, 014 and 015 ok (`ok (0.9.5)`) |

Q-live-015 was also run against 014's `lua/open.lua` (the rest of the tree as in this slice). It failed at case 1 with "expected one SpecForge pane in wA, got {}", so the check catches the reported bug.

## Requirements

| ID | Check | Result |
| --- | --- | --- |
| FR-001 | Q-live-015 case 1: a non-Git workspace whose pane reported its folder with OSC 7, then `cd`'d into registered repoA, opens repoA's tab. Case 4: the same from repoA's linked worktree. | Pass |
| FR-002 | Q-live-015 case 3: a workspace in registered repoC with no worktree record, its pane `cd`'d into repoB: repoC's tab, `source workspace`, `root <repoC>`, one new SpecForge pane only. Q-live-014 steps 1–9 unchanged and passing. | Pass |
| FR-003 | Q-live-015 case 1: the tab opens in repoA's main workspace, which is focused, and a second press reuses the same pane. Case 4: a linked worktree resolves to the main checkout. The lock code is unchanged (Q-live-014 step 4). | Pass |
| FR-004 | Q-live-015 case 2: unregistered repoB from a non-Git workspace: one SpecForge pane in the focused workspace, its folder repoB; the workspace count is unchanged and repoB's own workspace has no SpecForge pane. | Pass |
| FR-005 | Code review: every candidate is resolved with `uv.fs_realpath` before `git rev-parse` (read-only), and every context and snapshot field is type-checked. Popup text: control characters are removed by `bin/message`; manual check in a pty: `ESC` and `BEL` in `SPECFORGE_MESSAGE` were not printed. | Pass |
| FR-006 | Q-live-015 case 5: neither folder in Git: workspaces, tabs and panes unchanged; the log has `stopped: Open SpecForge from a folder inside a Git repository`. | Pass |
| FR-007 | Q-live-015 case 5: `notification not shown: disabled` (research R3) and `popup ok`; a second `plugin pane open` of `message` answers `ui_busy`, so the popup is open and waiting for a key. `bin/message` in a pty (`script`): prints the message, exits after one key, the key is not echoed. `bin/open` with `PATH=/usr/bin:/bin` and a recording fake `HERDR_BIN_PATH`: `notification show`, then `plugin pane open --plugin specforge --entrypoint message --env SPECFORGE_MESSAGE=SpecForge needs Neovim 0.10 or newer`, exit 0. Look and any-key close in a real Herdr: dogfooding step 3. | Pass so far; look at dogfooding |
| FR-008 | Q-live-015: case 1's log has `source pane`, case 3's has `source workspace` and `root <repoC>`, case 5's has `no root:` with `workspace <folder> (not in Git)` and `pane <other folder> (not in Git)`. | Pass |
| FR-009 | `herdr-plugin/README.md` "What it does": the workspace's folder first, then the focused pane's, the workspace's wins when both are in Git; the popup and `[ui.toast]`; the new commands; the stale-folder limitation. | Pass |

## Success criteria

| ID | Check | Result |
| --- | --- | --- |
| SC-001 | Q-live-015 cases 1 and 4 (three presses); 10 tries in dogfooding step 1 | Automated pass; dogfooding open |
| SC-002 | Q-live-014 steps 1–9 unchanged and passing; Q-live-015 case 3 | Pass |
| SC-003 | Dogfooding step 3 (the popup within 2 s, one key closes it) | Open (dogfooding) |
| SC-004 | Q-live-015 log assertions in cases 1, 3 and 5 | Pass |
| SC-005 | Dogfooding by the maintainer | Open (dogfooding) |

## Dogfooding (T017)

Not run yet. Steps: [quickstart.md §2](quickstart.md#2-dogfooding-sc-003-sc-005).

## Reviews (T018)

Not run yet.

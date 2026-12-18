# Verification: Find the Project from the Focused Pane's Folder (015)

**Status:** accepted by the maintainer on 2026-12-18, after dogfooding (T017; fixes D1 and D2), Review 1 (fixes in `360bd5f`) and Review 2 (accept). Merged into `main`.

**Tested commit after dogfooding:** `fcabc9a` (fixes D1 and D2, Q-live-015 case 6), run on a fresh clone on 2026-12-18: `sh tests/offline.sh` exit 0, no `not ok`; `sh tests/herdr_live.sh` Q-live-005 to Q-live-015 ok (`ok (0.9.5)`).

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
| SC-001 | Q-live-015 cases 1, 4 and 6; dogfooding: every press from the `Munka` workspace with a pane in specforge or its worktree showed the tab once D1 and D2 were fixed, including the stale-folder press | Pass |
| SC-002 | Q-live-014 steps 1–9 unchanged and passing; Q-live-015 case 3 | Pass |
| SC-003 | Dogfooding steps 2–3: the popup appeared at once, one key closed it, tabs unchanged | Pass |
| SC-004 | Q-live-015 log assertions in cases 1, 3 and 5 | Pass |
| SC-005 | Dogfooding by the maintainer | Open (dogfooding) |

## Dogfooding (T017)

Started 2026-12-18 with the maintainer, the plugin linked from this worktree (`plugin_linked`, 0.2.0, no warnings). Steps: [quickstart.md §2](quickstart.md#2-dogfooding-sc-003-sc-005).

| Step | Result |
| --- | --- |
| 1 (pane in `~/Munka/specforge`, from the `~/Munka` workspace) | Root found (`source workspace`: the pane's folder was not stale, so Herdr already passed it as `workspace_cwd`, research R1). Found D1, fixed; the retest shows the tab, and later presses return to it. |
| 2 (specforge workspace, pane `cd ~`) | The popup, not the tab: `no root: workspace /Users/ancsingabor (not in Git)`. Herdr 0.9.5 has no folder of its own for a workspace without a worktree record (the `specforge` workspace was created by the plugin with `workspace create`), so `workspace_cwd` is the pane's folder, `~`. 014 stopped here too, so FR-002 and US2 hold; the quickstart's expectation was wrong and is corrected. The maintainer chose to keep this behaviour (option A) over a fallback to the workspace's other panes (option B), 2026-12-18. The README now says to press the key from a pane inside the project. |
| 3 (the popup) | Seen in step 2: readable, the right size, the right message. It closed on one key and left the tabs as they were (the maintainer). |
| 4 (pane in the 015 worktree, from the `~/Munka` workspace) | Landed on specforge's SpecForge tab, but in a second `specforge` workspace: D2, fixed. Retest after closing the duplicate: the same tab, one `specforge` workspace, both before and after `cd ~` in its first pane (log: `main workspace from our pane w1E:p2`). |
| Extra: the stale folder (research R2) | In `Munka` tab 2: `printf '\033]7;file://localhost/Users/ancsingabor/Munka\007'`, then `cd ~/Munka/specforge`. Herdr recorded `cwd` `~/Munka`, `foreground_cwd` `~/Munka/specforge`. The press showed the SpecForge tab; log `source pane`. This is the reported failure, reproduced on the maintainer's machine and fixed. |

**D1 (014 bug, found here):** when the plugin opened a *new* SpecForge tab, the TUI's view stayed on the workspace's first tab: `plugin pane open --focus` does not move the view (014's D1 was fixed only for an existing tab). It showed here because closing the old SpecForge tab also closed its workspace, so the press created a new one. Fix (in `fcabc9a`): after the rename, `open.lua` shows the new tab with `show_tab`, which focuses the workspace only when it is not the one already shown; a workspace just created with `--focus` counts as shown (014's D2). Q-live-005 to Q-live-015 still pass; the view itself is checked only by hand, as headless Herdr has no screen.

**D2 (014 bug, found here):** a project's main workspace without a worktree record was recognised only by its first pane's folder. After step 2's `cd ~` in that pane, the next press no longer found the `specforge` workspace and created a second one. Fix (in `fcabc9a`): workspaces with a worktree record decide first, as before; then the workspace holding the plugin's own live SpecForge pane for the root (recorded in `panes.json` with the same `terminal_id`, running in the root) is the project's, logged as `main workspace from our pane`; only then the first pane's folder. (Review 1 B1 moved the own-pane check after the first-pane check.) New Q-live-015 case 6 moves the first pane of repoC's workspace out of repoC and presses from a general workspace: no new workspace, the same tab. It fails without the fix ("a second workspace was created for repoC") and passes with it, as do Q-live-005 to Q-live-015.

## Reviews (T018)

### Review 1 (independent agent, 2026-12-18, on `ae6744f`)

Recommendation: accept after fixes (B1, L1, L2). Both suites passed for the reviewer. The maintainer had all of the fixes below made.

| ID | Finding | Resolution |
| --- | --- | --- |
| B1 | The D2 own-pane check ran before 014's first-pane check, so a tab opened in a general workspace while the project was unregistered (FR-004) won, after registration, over the project's own workspace | Fixed: the own-pane check runs last. New Q-live-015 case 7 fails with the old order and passes with the fix. Remaining edge, accepted: when the first-pane check fails *and* such an older tab is still open, that tab's workspace is used. |
| L1 | For candidate 1, an unregistered repository's tab started in the root, not the workspace's folder as in 014 | Fixed: `real(workspace_cwd)`, else the root |
| L2 | `verification.md` called D1 and D2 uncommitted | Fixed |
| N1 | `tr` in a UTF-8 locale stops at an invalid byte | Fixed: `LC_ALL=C tr`; multibyte letters such as ő are kept |
| N2 | A long message pushed the header out of the 64×7 popup | Fixed: `fold -s -w 60`, popup height 9 |
| N3 | A folder from Herdr could hold a newline and forge a log line | Fixed: control characters become `?` in the `no root:` line |
| N4 | `bin/open` left the notification's output in the log | Fixed: silenced |
| N5 | The popup's close on a key is checked by hand only | Accepted: dogfooding step 3 |
| N6 | D1 for a new tab in an existing workspace was checked by hand in one path | Already covered: the D1 retest was that path (workspace `w1D` existed, the tab was new) |
| N7 | Workspaces with a record now precede those without | Accepted; stated in the contract |

### Review 2 (independent agent, 2026-12-18, on `360bd5f`)

Recommendation: accept. Both suites passed for the reviewer (Q-live-015 with cases 1–7). Every Review 1 fix is confirmed, and N5–N7 are found reasonable. G1–G7 hold, and no regression from `360bd5f` was found. Checked in passing: `fold` counts characters in the maintainer's `hu_HU.UTF-8` locale (it runs outside `LC_ALL=C`), and `gsub` as a concatenation operand yields one value.

| ID | Finding | Resolution |
| --- | --- | --- |
| L1 | The README and the contract named `stty`, `dd` and `tr`, not `fold` | Fixed: both lists, and the contract's popup step 1 |
| N1 | The 9-row popup holds about three 60-column message lines; only a path over about 150 characters would push the header off | Accepted; every current message fits |

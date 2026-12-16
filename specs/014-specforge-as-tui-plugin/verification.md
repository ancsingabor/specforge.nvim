# Verification: SpecForge as a Herdr TUI Plugin (014)

**Status:** accepted by the maintainer on 2026-12-16, after dogfooding (T013; fixes D1–D4), Review 1 and Review 2 (T014). Merged into `main`. The `herdr-plugin` topic is added only with the maintainer's go-ahead.

**Tested commit:** `062ed52`, run on a fresh clone of that commit on 2026-12-15 (T012). Herdr 0.9.5, Neovim 0.12.2, macOS. Before the commit, the same suites also passed twice in the worktree.

| Suite | Result |
| --- | --- |
| `sh tests/offline.sh` | exit 0. No suite changed, because the Lua core is unchanged. |
| `sh tests/herdr_live.sh` | Q-live-005, 006, 007, 008, 012 and 014 ok (`ok (0.9.5)`) |

## Requirements

| ID | Check | Result |
| --- | --- | --- |
| FR-001 | `herdr-plugin/` is a separate top-level folder. `git diff main -- lua/ plugin/ herdr-app/` is empty. | Pass |
| FR-002 | Q-live-014: `plugin link` reports `plugin_linked` with no `warnings`, and `plugin unlink` leaves `plugins.json` and `config.toml` as before. Dogfooding step 5: GitHub `install`, `update` and `uninstall`. There is no installer. | Pass |
| FR-003 | Q-live-014: the parsed manifest has `min_herdr_version` 0.9.5 and platforms `["macos"]`. | Pass |
| FR-004 | Q-live-014: the `[[keys.command]]` block read from `herdr-plugin/README.md` reloads with `status: applied` and no diagnostics. The action opens the tab in the main checkout's workspace, from the linked worktree's workspace. | Pass |
| FR-005 | Q-live-014: a second press gives the same pane and `terminal_id` (G1, G2). Two presses at once give one tab (the lock). The restored leftover tab after a server restart is replaced, leaving one tab (R12). | Pass |
| FR-006 | Code review: `open.lua` runs only the commands in the contract's list. It never sends input to a pane. | Pass |
| FR-007 | The dashboard inside the tab worked in dogfooding: `n`, the inbox answer, the audit trail (T013, SC-004). The core changed only for D3 (the judge lock). | Pass |
| FR-008 | Neovim missing: `bin/open` run with `PATH=/usr/bin:/bin` and a recording fake `HERDR_BIN_PATH` called `notification show SpecForge --body SpecForge needs Neovim 0.10 or newer` and exited 0 (manual check). SpecForge missing: Q-live-014 reads "SpecForge is not installed in this Neovim" on the pane's screen, and the tab stays open. | Pass |
| FR-009 | Q-live-014: from a workspace outside Git, no workspace or tab is created. From unregistered `repoB-001`, the tab opens in that workspace, focus stays there, no workspace is created, and `repoB`'s own workspace is left alone. | Pass |
| FR-010 | `herdr-plugin/README.md` lists every command and says the plugin uses no network. The registry is only read. | Pass |
| FR-011 | `git diff main -- herdr-app/` is empty. Q-live-012 passes. | Pass |
| FR-012 | The manifest's required fields parse (`plugin link`). The README has the install line. The `herdr-plugin` topic waits for acceptance. | Pass so far; topic after acceptance |
| FR-013 | Q-live-014 runs under `tests/herdr_live.sh`'s temporary HOME and `XDG_*`, and refuses to run if Herdr's config folder is outside it. | Pass |
| FR-014 | The root README has a "Using SpecForge with Herdr" section: the plugin for the TUI, the mod for the app. | Pass |
| FR-015 | VISION.md lists 014, renumbers Evidence Hooks to 015, and says the TUI is reached through the plugin. | Pass |

## Success criteria

| ID | Check | Result |
| --- | --- | --- |
| SC-001 | Q-live-014 (link, no warnings, key block applied); dogfooding step 5 (GitHub install) | Pass |
| SC-002 | Q-live-014, plus well over 10 presses in dogfooding, about 9 of them after fixes D1 and D2 | Pass |
| SC-003 | Q-live-014 (link and unlink); dogfooding step 5: `config.toml` and `plugins.json` byte-identical before the install and after the uninstall | Pass |
| SC-004 | Dogfooding step 3 | Pass |
| SC-005 | `git diff main -- herdr-app/` is empty, and Q-live-012 passes. | Pass |
| SC-006 | Listing checklist below | Open until acceptance |
| SC-007 | Dogfooding (T013), then the maintainer's acceptance on 2026-12-16 | Pass |

## Listing checklist (SC-006)

- [x] `herdr-plugin/herdr-plugin.toml` has `id`, `name`, `version` and `min_herdr_version`, and they parse (`plugin link` reports them). This must still be true on the default branch after the merge.
- [ ] The repository is public, not a fork and not archived. Check this at acceptance.
- [x] The README has the install line `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin`, the key block, the list of commands and the choice between plugin and mod.
- [ ] The topic `herdr-plugin` is **waiting for acceptance** (FR-012). Then confirm that the marketplace card appears.

## Dogfooding (T013), 2026-12-15, with the maintainer

Done in the maintainer's own Herdr TUI (0.9.5), with the plugin linked from this worktree and the README's key block (`ctrl+b f`) in their config.

- **Step 1:** link and key block. The first reload reported `partial`, because the `[[keys.command]]` header line was lost when the block was copied into `config.toml`. With the header added, it reported `status: applied` and no diagnostics. The plugin README is correct; the header was simply lost in copying.
- **Step 2 (SC-002):** the first press, from the `014-specforge-as-tui-plugin` worktree workspace, opened a `SpecForge` tab in specforge's main workspace, with the maintainer's LazyVim and the live dashboard. After fixes D1 and D2, about 9 more presses worked: from the worktree workspace, from other tabs and panes, from a new tab, and double presses. Each showed the same session, the cursor stayed where it was left, and there was never a second tab.
- **Step 3 (SC-004):** from the specforge tab, `n` on sf-dogfood started `003-014-plugin-check` (worktree, workspace and Claude). A press in its workspace created the `sf-dogfood` main workspace with its own SpecForge tab (the registered-project path). From that tab's inbox, the question "Should the button be blue or green?" was answered `Blue`. It was confirmed, Claude carried on, and the answer was recorded in the audit trail like any other.
- **Step 4:** `:qa` in a SpecForge tab closed the tab. The next press opened a fresh one.
- **Step 5 (GitHub install, update and uninstall; SC-001, SC-003):** the branch was pushed with the maintainer's go-ahead, and the linked plugin was unlinked first, since Herdr refuses an install over a link with the same ID.
  - `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin --ref 014-specforge-as-tui-plugin --yes` previewed commit `33b1f68` (1 action, 1 pane, no build, startup, event or link-handler commands) and installed it.
  - A press from the 014 worktree focused the existing SpecForge tab (`focus wX:p5 specforge/dashboard`). The tab opened by the linked copy still counted as the plugin's after the reinstall, so no Neovim was closed.
  - `herdr plugin update specforge --yes` answered `specforge is already up to date.`
  - `herdr plugin uninstall specforge` answered `Uninstalled specforge.` It takes no `--yes`.
  - `config.toml` and `plugins.json` were byte-identical before the install and after the uninstall (`[]`). Herdr's own `plugins/config` and `plugins/github-installations` folders stay, as research R8 expected.

**Verdict:** the maintainer did steps 1–5 together with Claude on 2026-12-15, and all of them passed after fixes D1–D3. SC-007 still needs the maintainer's acceptance, after the reviews.

### Findings and fixes

- **D1 — the screen did not follow `plugin pane focus`.** After the first press, later presses ran and Herdr answered `specforge/dashboard`, but the maintainer's screen stayed where it was. `plugin pane focus` changes Herdr's state, which is all research R3 and Q-live had checked, but the TUI's view does not follow it. **Fix:** the plugin keeps `plugin pane focus` as the ownership check, then runs `workspace focus` and `tab focus`. Q-live-014 now also checks the focused workspace and tab after the second press.
- **D2 — a press inside the SpecForge tab jumped to another project's tab.** A press in sf-dogfood's SpecForge tab (or from another tab of the same workspace) moved the screen to specforge's SpecForge tab. The plugin had found the right pane (log: `focus w14:p2 specforge/dashboard`). On an isolated server, `plugin pane focus` on a focused pane changes nothing, so the jump came from `workspace focus` on the workspace that was already focused, as seen in the real TUI. **Fix:** a press in the focused SpecForge pane does nothing (`already shown`), and `workspace focus` runs only when the target workspace is not the focused one. Both cases were confirmed by the maintainer.
- **D3 — every open SpecForge Neovim ran its own judge.** With one tab per project, plus a hand-started dashboard, each turn was judged three times (three `judge` records, three model calls). In auto mode, two Neovims could have replied to the same turn: each re-reads the screen before sending, but two judgements that end at the same moment could both pass that check. Both the "judged once" memory and the send guard lived inside one Neovim. **Fix (core change, so G4 no longer holds, with the maintainer's agreement):** `lua/specforge/judgelock.lua`. The first Neovim that needs the judge creates a lock file holding its PID and keeps it until it exits (per project and released when watching stops, since Review 1 L2). The other Neovims leave the judge off and list waiting items from the adapter's reading, as with the judge off. A lock whose process is gone is taken over. Test: `tests/waiting.lua` case "014 D3". Dogfooding: after restarting the tabs, one Neovim held the lock (a plugin tab's `nvim`), and the next turn had one judge record.
  - **To revisit later (maintainer):**
    - Only the lock holder shows the judge's proposals in its inbox, so in the other tabs, `y` (accept) has nothing to accept.
    - Which Neovim holds the lock depends on which one needed the judge first.
    - A PID reused by an unrelated process keeps a stale lock until that process ends.
    - Alternatives: one SpecForge tab for all projects, a judge per project, or a separate judge process.
- **D4 — the restart cleanup closed a live Neovim.** After the GitHub test, the plugin was uninstalled and linked again. Herdr then answered `plugin_pane_not_found` for the maintainer's live SpecForge tab, and the plugin closed it as a restart leftover (log: `close leftover wX:t4`, then `opened wX:p6`). An isolated probe showed that a live pane keeps its `terminal_id` after an unlink and relink, while a pane restored after a restart gets a new one and runs a plain shell. **Fix:** the plugin records the pane ID and terminal ID of each pane it opens in `$HERDR_PLUGIN_STATE_DIR/panes.json`, and shows a recorded pane whose terminal ID is unchanged. It closes only a recorded pane whose terminal ID changed, and leaves unrecorded panes alone. This gives up research R3's "no state". Q-live-014 now unlinks and relinks between two presses and checks that the same pane and terminal are shown. The restart step still closes the leftover.
- **"The first press does nothing" (reported by the maintainer, not reproduced):** after the D4 fix, 5 presses from the 014 worktree workspace, made 10–25 s apart, each produced one log entry (`focus wX:p6 specforge/dashboard`, about 85 ms) and moved the screen on the first try. The likely cause was D4: closing the tab and starting a fresh Neovim looks like nothing happened for a moment.
- **Logging:** the action now writes one line per decision to Herdr's plugin log (`herdr plugin log list --plugin specforge`). This is how D1 and D2 were found.

## Design notes and corrections made at implementation

- **Pane command (R6):** the planned Vimscript `if exists(':SpecForge') == 2 | SpecForge | else | echo … | endif` did not work. `:SpecForge` takes `| else …` as its argument, so with SpecForge installed it would get junk arguments, and without it the `else` branch never runs. An `echo` would also be hidden by Neovim's intro screen. The command is now a Lua one-liner that runs `:SpecForge` or puts the message into the buffer, marked unmodified so that `:q` still closes the tab. Q-live-014 caught it. research.md and the contract are updated.
- **Herdr errors go to stderr:** Herdr prints a result as JSON on stdout and an error as JSON on stderr, with exit status 1. `open.lua` reads stderr on failure. Before this fix, `plugin_pane_not_found` was missed and the restart leftover was kept, which Q-live-014 caught.
- **Worktree provenance is not always there (R4):** a workspace gets `worktree` provenance only once its repository has a linked worktree. A workspace without it is judged by Git in its first pane's folder: it is the main checkout when `--show-toplevel` and the parent of `--git-common-dir` both resolve to the root. The plugin also reads `worktree` from the action context first.
- **Closing a main workspace:** Herdr 0.9.5 refuses to close a main workspace alone while linked-worktree workspaces exist (`workspace_group_close_required`). So Q-live-014 closes the group, reopens `repoA-001` as a plain workspace and presses from there. This also covers the Git fallback above.
- **`herdr worktree create`** opens the repository's own workspace when none is open (as 005 found). For unregistered `repoB`, the test checks that the plugin leaves that workspace alone, rather than checking that none exists.
- **`plugins.json` after unlink:** before the first link the file does not exist. After unlink it holds `[]`. Both are the same empty plugin list, so SC-003 compares the decoded lists.
- **Lock:** `$HERDR_PLUGIN_STATE_DIR/open.lock` is a `mkdir` lock. If it is held and less than 10 s old, the action exits silently. If it is older, it is treated as stale and taken over. It is removed after the action, including after errors (`pcall`).
- **Errors:** every expected stop (no Git, a missing main checkout, a Herdr refusal) becomes a Herdr notification. The action always exits 0, so Herdr's plugin log shows `succeeded` even after a notification.

## Independent Review 1

**Reviewer:** an independent agent with no part in writing the slice, judging against the 014 documents, the constitution and the full `git diff main...HEAD`. It ran both test scripts with every `HERDR_*` and `HC_*` variable unset, and raced 10 headless Neovims on `judgelock.acquire()` for 30 rounds under a scratch `XDG_STATE_HOME`. It touched no real Herdr session or state and changed no repository files.

**State reviewed:** `0345660`, clean tree. `sh tests/offline.sh` exited 0: 7 suites, 180 passed (including "014 D3"); release checks ok. `sh tests/herdr_live.sh`: Q-live-005, 006, 007, 008, 012 and 014 ok, `ok (0.9.5)`.

**Verdict:** pass with fixes. FR-001–009 and FR-011–015 pass. FR-010 fails on the README's command list (B1). SC-001–006 pass. SC-007 waits for the maintainer.

**Blockers:**
- **B1 (FR-010):** the README and the contract's lists of commands leave out `herdr workspace focus` and `herdr tab focus`, which the D1 and D2 fixes added (`open.lua:213`, `215`). Contract step 5 doesn't mention them either. Fix: add both commands to the README, the contract's list and contract step 5.

**Limitations:**
- **L1 (D3), two Neovims can both take the judge lock:** reading the lock, removing a stale one and creating a new one are separate steps (`judgelock.lua:65-72`). Neovim B, having read the same dead PID, can remove A's fresh lock. A reader can also see an empty lock between `create` and the PID write, and remove it. A probe seeded a dead PID and started 10 Neovims in the same millisecond: 2 of 15 rounds gave two holders. Takeover happens when the old holder exits, which is also when every Neovim handles the same finished turn. Fix: write the PID to a temporary file and `fs_link` it into place (atomic, never empty). To take over a stale lock, rename it to a unique name, then check it again.
- **L2 (D3), a holder that stops judging keeps the lock:** the lock lasts as long as the process, but judging stops when the dashboard closes with `watch = false`, or when the holder's config has the judge off for a project. No Neovim then judges, and only an `audit.debug` line shows it. Fix: release the lock when feeding stops, or keep it alive with a heartbeat and treat an old lock as stale.
- **L3 (FR-010), reads beyond the focused workspace's folder:** for workspaces without provenance, `is_main` (`open.lua:84-89`) runs `git rev-parse` in the first pane's folder of other workspaces, unrelated projects included. Fix: only check panes whose resolved cwd is under the root, or document it.

**Notes:**
- **N1:** D4 cannot close a live Neovim. Closing needs a recorded pane, `plugin_pane_not_found`, a changed terminal ID, the `SpecForge` labels and a tab with a single pane. A missing or corrupt `panes.json` reads as empty, so the worst case is a second tab. The design assumes Herdr changes a terminal ID only on a restart; that is checked for relink and restart only.
- **N2:** the stale takeover of `open.lock` can race, but only after a press has hung for 10 s or more, because `vim.system():wait()` has no timeout. Low impact.
- **N3:** "The main checkout … is missing" also stops an unregistered linked worktree whose main checkout is gone, although contract step 3a limits it to registered projects. Harmless.
- **N4:** a non-string `plugin_id` or `entrypoint` from Herdr makes the log line throw (`open.lua:232`). The `pcall` turns that into a notification. `tostring` both.
- **N5:** `bin/open` checks that `nvim` exists, not that it is 0.10 or newer. On 0.9 the action fails without a notification.
- **N6:** PID reuse, non-holders showing no proposals, and which Neovim holds the lock are already in the "to revisit" list. These are trade-offs, not defects.
- **N7:** checked: the unregistered path (no workspace created or focused), root canonicalisation matching `registry.M.has`, and Herdr arguments always passed as argument lists, never through a shell.

**Fixes after Review 1** (2026-12-15, at the maintainer's go-ahead: B1, L1, L2, L3, N4 and N5 fixed; N2, N3 and N6 accepted as recorded):
- **B1:** the README and the contract list `herdr workspace focus` (only when switching from another workspace) and `herdr tab focus`. Contract step 5 now describes the D1 and D2 focus steps. The README also says where `git rev-parse` runs.
- **L1:** `judgelock.lua` creates the lock atomically: the PID is written to a temporary file, which is then hard-linked into place, so the lock is never empty and only one link can succeed. A stale lock is replaced by one Neovim at a time, under a takeover folder made with `mkdir`, and checked again inside it. A rename-and-check-again variant still gave 1 wrong round in 15, so it was not used. Regression test: `tests/waiting.lua` "014 Review 1 L1" races 8 Neovim processes on a stale lock, 5 rounds, and expects exactly one holder. The same race run for 15 rounds against the code before the fix gave 3 wrong rounds, and 30 rounds against the fixed code gave none. Because the test is probabilistic, 5 rounds catch the old bug about two times in three.
- **L2:** the lock is per project: `stdpath('state')/specforge/judge/<sha256(main checkout)>.lock`. A Neovim with the judge off for a project never holds that project's lock. `inbox.stop()`, called when a Neovim no longer watches agents, gives up every lock it holds. The "014 D3" test checks both.
- **L3:** the Git fallback in `is_main` runs only in pane folders inside the project root.
- **N4:** the log line converts `plugin_id` and `entrypoint` with `tostring`.
- **N5:** `lua/open.lua` first checks `has('nvim-0.10')`. On an older Neovim, it shows "SpecForge needs Neovim 0.10 or newer" through `vim.fn.system` and stops. Not run on 0.9, because none is installed.

After the fixes, `sh tests/offline.sh` exited 0 (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23; release checks ok), and `sh tests/herdr_live.sh` printed Q-live-005…014 ok.

## Independent Review 2

**Reviewer:** an independent agent with no part in the slice or in Review 1. It read verification.md, the contract, the README, `git diff 0345660..ac0d12c` and the relevant parts of `main...HEAD`. It ran both test scripts with every `HERDR_*` and `HC_*` variable unset, and raced `judgelock.acquire()` across headless Neovims under a scratch `XDG_STATE_HOME`. It touched no real Herdr session or state and changed no repository files.

**State reviewed:** `ac0d12c`, clean tree. `sh tests/offline.sh` exited 0: 181 passed, 0 failed (waiting 16, including "014 D3" and "014 Review 1 L1"); release checks ok. `sh tests/herdr_live.sh`: Q-live-005, 006, 007, 008, 012 and 014 ok, `ok (0.9.5)`.

**Review 1 fixes:**
- **B1 — confirmed.** Every command run by `bin/open` and `open.lua` is listed in the README (`README.md:52-65`) and the contract. Contract step 5 describes the D1 and D2 focus steps.
- **L1 — confirmed.** The hard-linked create never leaves an empty lock, and only one link can succeed. Stale replacement is serialised by the `.takeover` folder, which checks again inside. Racing 10 Neovims for 40 rounds with no lock and 40 rounds with a stale lock gave 0 bad rounds. A 5 s-old leftover takeover folder still gave exactly one holder (3 of 6 rounds).
- **L2 — confirmed.** The lock is per project (`judgelock.lua:27`, `inbox.lua:443`) and is taken only with the judge on. It is released in `inbox.stop()` and on `VimLeavePre`, and only if the file names this PID. A non-holder never reaches `judge_rec`, so it cannot auto-reply. `stop_herdr` is called only from the tests' `M._reset()`.
- **L3 — confirmed** (`open.lua:93-97`). **N4 — confirmed** (`open.lua:242`). **N5 — confirmed by reading only**; no Neovim 0.9 is installed.
- **D1, D2, D4 — still hold.** The fix commit doesn't touch them, and Q-live-014 passes, including the unlink-and-relink and restart steps.

**New findings:** no blockers, no limitations.
- **R-N1:** removing a stale takeover folder is stat-then-rmdir, so after a crash or a stall of more than 5 s inside the mutex, two Neovims could replace the lock at once. That gives two holders for one turn, until the loser's next `acquire()` steps down. During those 5 s no Neovim judges, and finished turns are listed without a judgement. Low impact.
- **R-N2:** the lock key is `rec.main or rec.project`, and `rec.main` is nil for a worktree's agents until the dashboard's Git reads finish. That normally leaves the judge off for them. Only a worktree path listed in `judge.projects` could make two Neovims use different locks for the same agent. An edge case.

**Recommendation:** accept. R-N1 and R-N2 are recorded as notes, with no fix needed in this slice.

## Acceptance

On 2026-12-16 the maintainer accepted 014 after Review 2. Accepted as recorded:
- Review 1 notes N2, N3 and N6;
- Review 2 notes R-N1 and R-N2;
- the D3 "to revisit later" list (judge lock per project, or one tab for all projects).

Usage decision: the plugin's tabs are the maintainer's only SpecForge. Their Neovim config now loads SpecForge only on `:SpecForge` (`cmd = "SpecForge"` instead of `lazy = false`), so editing Neovims no longer run the watcher or take the judge lock. Agents are started from the dashboard with `n` and `A`.

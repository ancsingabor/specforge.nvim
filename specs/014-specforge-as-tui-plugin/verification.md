# Verification: SpecForge as a Herdr TUI Plugin (014)

**Status:** implemented (T001–T012). Dogfooding (T013) and Review 1 and Review 2 (T014) are still to come.

**Tested tree:** uncommitted changes on top of `e56294c`, run in the 014 worktree on 2026-12-15. Herdr 0.9.5, Neovim 0.12.2, macOS. Record the commit hash here once the maintainer has the slice committed.

| Suite | Result |
| --- | --- |
| `sh tests/offline.sh` | exit 0. No suite changed, because the Lua core is unchanged. |
| `sh tests/herdr_live.sh` | Q-live-005, 006, 007, 008, 012 and 014 ok (`ok (0.9.5)`), on two runs in a row |

## Requirements

| ID | Check | Result |
| --- | --- | --- |
| FR-001 | `herdr-plugin/` is a separate top-level folder. `git diff main -- lua/ plugin/ herdr-app/` is empty. | Pass |
| FR-002 | Q-live-014: `plugin link` reports `plugin_linked` with no `warnings`. `plugin unlink` leaves `plugins.json` and `config.toml` as before. There is no installer. The GitHub `install`, `update` and `uninstall` are checked in dogfooding (T013). | Pass (link); install in T013 |
| FR-003 | Q-live-014: the parsed manifest has `min_herdr_version` 0.9.5 and platforms `["macos"]`. | Pass |
| FR-004 | Q-live-014: the `[[keys.command]]` block read from `herdr-plugin/README.md` reloads with `status: applied` and no diagnostics. The action opens the tab in the main checkout's workspace, from the linked worktree's workspace. | Pass |
| FR-005 | Q-live-014: a second press gives the same pane and `terminal_id` (G1, G2). Two presses at once give one tab (the lock). The restored leftover tab after a server restart is replaced, leaving one tab (R12). | Pass |
| FR-006 | Code review: `open.lua` runs only the commands in the contract's list. It never sends input to a pane. | Pass |
| FR-007 | No core change (R7). The dashboard inside the tab is checked in dogfooding (T013, SC-004). | T013 |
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
| SC-001 | Q-live-014 (link, no warnings, key block applied). The GitHub install is checked in T013. | Pass (link); T013 |
| SC-002 | Q-live-014 covers the first press, a repeat and a double press. The 10-press run is in T013. | T013 |
| SC-003 | Q-live-014 (link and unlink). The GitHub install and uninstall are checked in T013. | Pass (link); T013 |
| SC-004 | T013 | Open |
| SC-005 | `git diff main -- herdr-app/` is empty, and Q-live-012 passes. | Pass |
| SC-006 | Listing checklist below | Open until acceptance |
| SC-007 | T013 | Open |

## Listing checklist (SC-006)

- [x] `herdr-plugin/herdr-plugin.toml` has `id`, `name`, `version` and `min_herdr_version`, and they parse (`plugin link` reports them). This must still be true on the default branch after the merge.
- [ ] The repository is public, not a fork and not archived. Check this at acceptance.
- [x] The README has the install line `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin`, the key block, the list of commands and the choice between plugin and mod.
- [ ] The topic `herdr-plugin` is **waiting for acceptance** (FR-012). Then confirm that the marketplace card appears.

## Design notes and corrections made at implementation

- **Pane command (R6):** the planned Vimscript `if exists(':SpecForge') == 2 | SpecForge | else | echo … | endif` did not work. `:SpecForge` takes `| else …` as its argument, so with SpecForge installed it would get junk arguments, and without it the `else` branch never runs. An `echo` would also be hidden by Neovim's intro screen. The command is now a Lua one-liner that runs `:SpecForge` or puts the message into the buffer, marked unmodified so that `:q` still closes the tab. Q-live-014 caught it. research.md and the contract are updated.
- **Herdr errors go to stderr:** Herdr prints a result as JSON on stdout and an error as JSON on stderr, with exit status 1. `open.lua` reads stderr on failure. Before this fix, `plugin_pane_not_found` was missed and the restart leftover was kept, which Q-live-014 caught.
- **Worktree provenance is not always there (R4):** a workspace gets `worktree` provenance only once its repository has a linked worktree. A workspace without it is judged by Git in its first pane's folder: it is the main checkout when `--show-toplevel` and the parent of `--git-common-dir` both resolve to the root. The plugin also reads `worktree` from the action context first.
- **Closing a main workspace:** Herdr 0.9.5 refuses to close a main workspace alone while linked-worktree workspaces exist (`workspace_group_close_required`). So Q-live-014 closes the group, reopens `repoA-001` as a plain workspace and presses from there. This also covers the Git fallback above.
- **`herdr worktree create`** opens the repository's own workspace when none is open (as 005 found). For unregistered `repoB`, the test checks that the plugin leaves that workspace alone, rather than checking that none exists.
- **`plugins.json` after unlink:** before the first link the file does not exist. After unlink it holds `[]`. Both are the same empty plugin list, so SC-003 compares the decoded lists.
- **Lock:** `$HERDR_PLUGIN_STATE_DIR/open.lock` is a `mkdir` lock. If it is held and less than 10 s old, the action exits silently. If it is older, it is treated as stale and taken over. It is removed after the action, including after errors (`pcall`).
- **Errors:** every expected stop (no Git, a missing main checkout, a Herdr refusal) becomes a Herdr notification. The action always exits 0, so Herdr's plugin log shows `succeeded` even after a notification.

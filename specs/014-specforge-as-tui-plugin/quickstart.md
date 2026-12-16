# Validation guide: SpecForge as a Herdr TUI Plugin

This guide keeps testing lean: one automated live check (Q-live-014), the 012 regression check and one dogfooding session. Contract: [tui-plugin.md](contracts/tui-plugin.md).

## Prerequisites

- Herdr TUI 0.9.5, Neovim 0.10 or newer, Git.
- Run every automated check under an isolated HOME. `tests/herdr_live.sh` provides one. Never run them against the maintainer's own Herdr session or plugin registry (FR-013).

## Q-live-014 (automated, `tests/herdr_live.sh`)

The script uses a headless `herdr server` under a temporary HOME, with a throwaway Git repository `repoA` (registered by writing its record into the isolated `stdpath('state')`) and one linked worktree `repoA-001`, each opened as a workspace. A second repository `repoB`, which is not registered, has a linked worktree `repoB-001`.

| Step | Expected | Requirements |
| --- | --- | --- |
| `herdr plugin link herdr-plugin` | `plugin_linked`, no `warnings`, `min_herdr_version` 0.9.5, platforms `macos` | FR-002, FR-003, SC-001 |
| Add the README's key block to `config.toml`, then `herdr server reload-config` | `status: applied`, no diagnostics | FR-004 |
| Focus `repoA-001`, then invoke `specforge.open` | Focus moves to `repoA`'s workspace. A new tab labelled `SpecForge` holds the plugin pane, with cwd `repoA` | FR-004, Q2 |
| Invoke again from `repoA-001` | No new tab. The same pane ID and the same process ID | FR-005, G1, G2 |
| Invoke twice at once | Exactly one SpecForge tab | R3 lock |
| Close `repoA`'s workspace, then invoke from `repoA-001` | `repoA`'s workspace is recreated, with one SpecForge tab | Edge case |
| Invoke from a workspace outside any Git repository | A notification. No tab and no workspace created | FR-009 |
| Invoke from `repoB-001` (`repoB` not registered) | The tab opens in `repoB-001`'s workspace. No `repoB` workspace is created | FR-009, Constitution V |
| Restart the isolated server, then invoke from `repoA-001` | The restored leftover SpecForge tab is closed. One live SpecForge tab | R12, FR-005 |
| In the pane, `nvim` runs with no SpecForge installed (isolated HOME) | The tab stays open, and the screen shows the "not installed" message | FR-008 |
| `herdr plugin unlink specforge`, then compare `plugins.json` and `config.toml` with the start (the key block removed by the test) | Identical | SC-003 |

The pane's Neovim runs with the isolated HOME's empty configuration, so the dashboard itself is not exercised here. Dogfooding covers it.

## 012 regression (SC-005, FR-011)

- Run `git diff main -- herdr-app/`. It must show nothing.
- `tests/herdr_live.sh` runs Q-live-012 unchanged, and it must pass.

## Dogfooding (maintainer, SC-002, SC-004, SC-007)

1. Link the plugin from this worktree: `herdr plugin link …/herdr-plugin`. Add the key block, then run `herdr server reload-config`.
2. In a feature workspace of SpecForge or sf-dogfood, press `prefix+f` 10 times, switching tabs and workspaces in between. Each press shows the project's dashboard, the same session (buffers and cursor kept) and never a second tab. (SC-002)
3. From the SpecForge tab, start a feature with `n` and answer one inbox item. The results and audit records are the same as from a hand-started Neovim. (SC-004)
4. Quit Neovim with `:q`: the tab closes. The next press opens a fresh tab.
5. Install from GitHub, then update and uninstall it. The maintainer chooses the source: a pushed feature branch with `--ref`, or `main` after the merge. Check that `plugins.json` and `config.toml` match their state before the install. (US2, SC-003)
6. Record the verdict in `verification.md`. (SC-007)

## Listing checklist (SC-006, before acceptance)

- [ ] `herdr-plugin/herdr-plugin.toml` on the default branch after the merge, with `id`, `name`, `version` and `min_herdr_version` parseable.
- [ ] The repository is public, not a fork and not archived.
- [ ] The README has the install line `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin`, the key block, the list of commands the plugin runs and the choice between plugin and mod.
- [ ] The topic `herdr-plugin` is added **after** acceptance (FR-012). Then confirm that the marketplace card appears within about 30 minutes.

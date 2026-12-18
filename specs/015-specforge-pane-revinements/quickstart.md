# Validation guide: Find the Project from the Focused Pane's Folder

What proves this slice works, and how to run it. The behaviour is defined in the [contract](contracts/tui-plugin.md).

## Prerequisites

- Herdr TUI 0.9.5, Neovim 0.10+, Git, on macOS.
- The plugin linked from this worktree (`herdr plugin link herdr-plugin`) for dogfooding. Automated checks link it only under an isolated HOME.

## 1. Automated boundary check (Q-live-015)

```sh
sh tests/herdr_live.sh
```

It must end with `herdr_live: Q-live-014 ok` and `herdr_live: Q-live-015 ok`. Q-live-015 runs under the same isolated server and checks:

| # | Setup | Expected | Covers |
| --- | --- | --- | --- |
| 1 | Workspace in a non-Git folder; its pane reports that folder with OSC 7, then `cd`s into a registered project | The project's SpecForge tab is shown in its main workspace; log has `source pane` | US1, FR-001, FR-003, SC-001 |
| 2 | As 1, but the repository is not registered | A tab opens in the focused workspace with its pane's folder in that repository; no workspace is added | FR-004 |
| 3 | Workspace in a registered project with no linked worktree, so no worktree record; pane `cd`'d into another repository, with OSC 7 still naming the project, so `workspace_cwd` stays in the project | The workspace's project, decided by `workspace_cwd`; log has `source workspace` | US2, FR-002, SC-002 |
| 4 | Non-Git workspace; pane `cd`'d into a linked worktree of a registered project | Root is the main checkout | US1 scenario 3 |
| 6 | repoC's workspace (no worktree record) with its first pane moved out of repoC; press from a non-Git workspace with a pane in repoC | The same SpecForge tab in repoC's workspace; no second workspace; log has `main workspace from our pane` (dogfooding D2) | FR-003 |
| 7 | A tab opened from a non-Git workspace while repoD was unregistered; repoD then registered, and the key pressed in repoD's own workspace | The tab opens in repoD's workspace; the earlier tab is left alone (Review 1 B1) | FR-003, FR-002 |
| 5 | Non-Git workspace; pane in another non-Git folder | No tab, pane or workspace added; log has `no root:` with both folders, `notification not shown: disabled` and `popup ok` | US3, FR-006, FR-008, SC-004 |

Also run the offline suite to show nothing else moved: `sh tests/offline.sh`.

## 2. Dogfooding (SC-003, SC-005)

In your own Herdr TUI, with the plugin linked from this worktree:

1. In the `~/Munka` workspace, open a new tab, `cd ~/Munka/specforge` and press `prefix+f`. The specforge SpecForge tab is shown (acceptance scenario 1).
2. In the specforge workspace, `cd ~` in a pane and press `prefix+f`. The popup says to open SpecForge from a folder inside a Git repository, as 014 would have stopped. Herdr 0.9.5 keeps no folder of its own for a workspace without a worktree record: its "workspace folder" is the focused pane's recorded folder (research R1), which is now `~`. Scenario 2 is covered by Q-live-015 case 3, where the recorded folder stays in the project.
3. In the `~/Munka` workspace, `cd ~` and press `prefix+f`. Within 2 seconds a small SpecForge popup says "Open SpecForge from a folder inside a Git repository". Press any key: it closes, and the tabs are as before (scenario 3, SC-003). `herdr plugin log list --plugin specforge` shows why.
4. In the `~/Munka` workspace, `cd` into a feature worktree of specforge and press `prefix+f`. The main checkout's SpecForge tab is shown (scenario 4).

Record the results, and any finding, in `verification.md`.

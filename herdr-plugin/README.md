# SpecForge for the Herdr TUI

This plugin opens [SpecForge](../README.md)'s Neovim dashboard in a Herdr tab, with one tab per project. The tab lives in the workspace of the project's main checkout. Press the key again and Herdr shows the same tab, so you're back in the same Neovim session. Quit Neovim with `:q` and the tab closes.

The plugin is only a launcher. Everything else, including the agent view, the inbox, answering, the judge and workspaces, is SpecForge running inside the tab.

## Prerequisites

- The Herdr TUI, version 0.9.5 or newer, on macOS
- Neovim 0.10 or newer for the plugin itself, and SpecForge installed in that Neovim (SpecForge needs 0.12; see the [main README](../README.md))

## Install, update, remove

```sh
herdr plugin install ancsingabor/specforge.nvim/herdr-plugin
herdr plugin update specforge
herdr plugin uninstall specforge
```

For development, link a checkout instead: `herdr plugin link <checkout>/herdr-plugin`, and remove it with `herdr plugin unlink specforge`.

## The key

The plugin never edits your Herdr configuration. Add this block to your Herdr `config.toml` yourself:

```toml
[[keys.command]]
key = "prefix+f"
type = "plugin_action"
command = "specforge.open"
description = "SpecForge"
```

Then apply it with `herdr server reload-config`. The answer should say `status: applied` and list no diagnostics. If you already use `prefix+f`, choose another key in the same block.

Without a key, you can run the action from a shell with `herdr plugin action invoke specforge.open`.

## What it does

When you press the key in a workspace, the plugin finds the project from the workspace's folder. If that folder isn't in a Git repository, it uses the folder of the pane you are in instead, so a pane that has `cd`'d into a project works from a general workspace such as `~/Munka`. When both folders are in Git, the workspace's folder wins. Herdr remembers its own folder for a workspace only when it made the workspace with `herdr worktree create`; otherwise the "workspace's folder" is the folder Herdr recorded for the pane you are in. So press the key from a pane inside the project: from a pane in `~`, even in the project's workspace, the popup tells you there is no project.

- **In a registered SpecForge project** (or one of its worktrees): the SpecForge tab opens in the workspace of the project's main checkout. If that workspace isn't open, the plugin creates it, labelled with the repository's name.
- **In a Git repository that SpecForge doesn't know yet**: the tab opens in the current workspace, and no other workspace is created or focused. The dashboard then offers to register the project.
- **Outside a Git repository**: a small popup says so and closes on any key, and nothing opens. Herdr's notification is sent too, but Herdr shows notifications only when `[ui.toast] delivery` is set in its configuration (it is `"off"` by default).
- **If a SpecForge tab already exists** for the project: it is focused, and nothing new opens.
- **After a Herdr restart**: Herdr restores SpecForge tabs without their Neovim. The next key press closes such a tab and opens a fresh one. It closes only tabs it opened itself and that Herdr has restarted, never a live Neovim.

## Every command the plugin runs

Herdr doesn't sandbox plugins, so here is the full list:

- `sh`
- `nvim --clean --headless -l` on the plugin's own script
- `nvim` with your own configuration, inside the tab
- `sh bin/message`, inside the message popup, which runs `stty`, `dd`, `tr` and `fold`
- `git rev-parse` (read-only), in the focused workspace's folder, in the focused pane's folder and in folders inside the same project
- `herdr api snapshot`
- `herdr workspace create`
- `herdr plugin pane focus`
- `herdr workspace focus`, only to switch to the main checkout's workspace from another workspace
- `herdr tab focus`
- `herdr plugin pane open`, for the SpecForge tab and for the message popup
- `herdr tab rename`
- `herdr tab close`, only for a leftover SpecForge tab restored after a restart
- `herdr notification show`

The plugin uses no network. In its Herdr state folder it writes only a short-lived lock folder and `panes.json`, which lists the panes it opened and their terminal IDs, so that it never mistakes a live SpecForge tab for one left over from a restart. It reads SpecForge's project registry but never writes to it. It never sends input to an agent and never labels a workspace.

## Limitations

- If you rename the SpecForge pane, the plugin no longer recognises it and opens a second tab.
- Herdr can keep an old folder for a pane when a program in it reported one. If that old folder is inside another Git repository, that repository's tab opens. The log (`herdr plugin log list --plugin specforge`) then shows `source workspace` and the root it used.
- Remote Herdr sessions are not tested.
- macOS only.
- For the Herdr **app** (not the TUI), use the [mod](../herdr-app/RECIPE.md) instead.

# Data Model: SpecForge as a Herdr TUI Plugin

The plugin stores almost no data. Everything below is read again from Herdr and Git on every key press (Constitution III, research R3). The exception is `panes.json` (D4, at the end).

## Project (derived)

| Field | Source | Rule |
| --- | --- | --- |
| `root` | The focused workspace's `worktree.repo_root`. When that is missing, the parent of `git rev-parse --git-common-dir` in `workspace_cwd` | Compared after resolving symlinks. It must exist (R4). |
| `name` | The last part of `root` | Used as the label of a workspace the plugin creates |
| `registered` | `stdpath('state')/specforge/projects/<sha256(root)>.json` exists (SpecForge's registry, read-only) | Decides the target workspace: the main workspace if registered, the focused workspace if not (FR-009) |

## Target workspace (Herdr)

For an unregistered repository, the target is the focused workspace. Nothing else is created or focused.

For a registered project, the target is the main workspace: the snapshot workspace whose `worktree.checkout_path` equals `root` and whose `worktree.is_linked_worktree` is false. There is at most one per project. If there is none, the plugin creates it.

## SpecForge tab (Herdr)

| Field | Source |
| --- | --- |
| `pane_id`, `tab_id` | A snapshot pane in the target workspace labelled `SpecForge` |
| Ownership | Confirmed only by `herdr plugin pane focus` answering `plugin_id = specforge` and `entrypoint = dashboard` |

### Lifecycle

```
absent ──key──▶ open (shown) ──another tab or workspace──▶ open (hidden) ──key──▶ open (shown)
   ▲                                       │
   └──── :q in Neovim, tab closed, or main workspace closed ┘
```

- When the tab is absent, a key press opens a new tab with a fresh Neovim.
- When the tab is open, a key press only focuses it.
- After a Herdr restart, the tab is restored as a leftover: labelled `SpecForge`, with no Neovim, and Herdr no longer treats it as the plugin's own (R12). The next key press closes that leftover (contract step 5a) and opens a fresh tab.

## Lock (transient)

`$HERDR_PLUGIN_STATE_DIR/open.lock/` is created with `mkdir` at the start of an action and removed at its end. A lock older than 10 s counts as stale and is removed.

## Opened panes (`$HERDR_PLUGIN_STATE_DIR/panes.json`, added for dogfooding finding D4)

This maps each pane the plugin opened, by pane ID, to its `terminal_id`. Entries for panes no longer in the snapshot are dropped on the next press. A SpecForge pane that Herdr does not recognise as the plugin's is treated like this:
- recorded with the same terminal ID: the plugin's live pane, shown;
- recorded with a different terminal ID: a leftover after a restart, closed;
- not recorded: left alone.

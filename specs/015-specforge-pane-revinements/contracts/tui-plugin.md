# Contract changes: SpecForge Herdr TUI plugin (015)

This contract lists only what changes from [014's contract](../../014-specforge-as-tui-plugin/contracts/tui-plugin.md). Everything not named here stays as 014 states it: the key block, steps 3a to 7, the lock and the guarantees G1 to G4.

## Manifest (`herdr-plugin/herdr-plugin.toml`)

| Field | Change | Requirement |
| --- | --- | --- |
| `version` | `0.1.0` → `0.2.0` | 014 FR-012 |
| `[[panes]]` (new) | `id = "message"`, `title = "SpecForge"`, `placement = "popup"`, `width = 64`, `height = 9`, `command = ["sh", "-c", "exec sh \"$HERDR_PLUGIN_ROOT/bin/message\""]` | FR-007 (research R4) |

## `bin/message` (new, POSIX `sh`)

Input: `SPECFORGE_MESSAGE` in its environment.

1. Delete control characters from the message, byte-wise (`LC_ALL=C tr -d '\000-\010\013-\037\177'`), because it can hold folder paths from Herdr (FR-005, Constitution V). Then fold it to 60 columns (`fold -s -w 60`) in the user's locale, so multibyte letters are not split.
2. Print `SpecForge`, a blank line, the message and `Press any key to close`.
3. Read one key with the terminal in raw mode, restore the terminal, and exit 0. Herdr then closes the popup.

It needs no Neovim, and it reads and writes no file.

## Action `specforge.open`: changed steps

Input: `HERDR_PLUGIN_CONTEXT_JSON` (`workspace_id`, `workspace_cwd`, `worktree`, `focused_pane_id`, `focused_pane_cwd`) and `herdr api snapshot`.

**Step 1** (missing Neovim, in `bin/open`): after the notification, open the message popup (see "Stop" below) with "SpecForge needs Neovim 0.10 or newer".

**Step 3** (root), replacing 014's step 3:
- If the context has no `workspace_id`, stop with "Open SpecForge from a Herdr workspace".
- Try these candidates in order. Resolve each with `realpath`, skip one already tried, and take the first that gives a root (research R2):

  | # | Candidate | Root from it | `source` |
  | --- | --- | --- | --- |
  | 1 | `worktree.repo_root` of the context, or of the focused workspace in the snapshot | the folder itself; if it does not resolve, stop with "The main checkout <path> is missing" (as 014) | `workspace` |
  | 2 | `workspace_cwd` | parent of `git rev-parse --path-format=absolute --git-common-dir` | `workspace` |
  | 3 | `foreground_cwd` of the snapshot pane whose `pane_id` is `focused_pane_id` | same as 2 | `pane` |
  | 4 | `focused_pane_cwd` | same as 2 | `pane` |

- If no candidate gives a root, log `no root:` and each candidate tried with its folder, then stop with "Open SpecForge from a folder inside a Git repository".

**Step 3a onwards**: as in 014, with these changes:
- For an unregistered repository, the new tab's `--cwd` is the folder of the candidate that gave the root (FR-004). For candidate 1 that is `workspace_cwd`, as in 014, or the root when it does not resolve.
- The main checkout's workspace of a registered root is, in order: a workspace whose worktree record says it is the main checkout; a workspace without a record whose first pane is in the root (014's Git check); then a workspace without a record holding the plugin's own live SpecForge pane for the root (recorded in `panes.json` with the same `terminal_id`, running in the root; dogfooding D2, logged as `main workspace from our pane`). Workspaces with a record now come before those without, whatever their order in the snapshot (Review 1 N7).
- A new SpecForge tab is shown like an existing one: `workspace focus` when the target is not the workspace on screen, then `tab focus` (dogfooding D1).

**Stop** (every stop with a message, in `lua/open.lua` and `bin/open`):
1. `herdr notification show SpecForge --body <message>`. Log its result when Herdr says it was not shown, for example `notification not shown: disabled`.
2. `herdr plugin pane open --plugin specforge --entrypoint message --env SPECFORGE_MESSAGE=<message>`. Log `popup ok`, or `popup failed: <code>` (for example `ui_busy`). Nothing else is tried after a failure.

A stop without a message (the lock is held) shows nothing, as in 014.

## Log lines (`herdr plugin log list --plugin specforge`)

| Line | When |
| --- | --- |
| `focused <ws> root <root> source <workspace\|pane> registered <bool>` | A root was found (FR-008). Replaces 014's line without `source`. |
| `no root: <source> <folder> (<reason>), …` | No candidate gave a root. `<reason>` is `not in Git` or `missing`. |
| `notification not shown: <reason>` | Herdr reported `shown: false`. |
| `popup ok` / `popup failed: <code>` | After every stop with a message. |

All other lines are as in 014.

## The plugin's effects (README, 014 FR-010)

Added to the list of what the plugin runs:
- `sh bin/message` (in the popup)
- `stty`, `dd`, `tr` and `fold` (in `bin/message`)

`herdr plugin pane open` is already listed; it now also opens the message popup. The plugin now reads the focused pane's folder, as well as the workspace's folder (amends 014 FR-010).

## Guarantees

- **G5 — existing workspaces unchanged:** when candidate 1 or 2 gives a root, the result is the one 014 gave (FR-002).
- **G6 — a stop is visible:** every stop with a message opens the popup, unless Herdr refuses it (`ui_busy`); then the notification and the log remain.
- **G7 — the popup leaves nothing:** it adds no pane, tab or workspace, and closes on any key.

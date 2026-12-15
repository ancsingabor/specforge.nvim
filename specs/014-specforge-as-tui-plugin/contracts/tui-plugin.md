# Contract: SpecForge Herdr TUI plugin

This contract sets out what the plugin declares to Herdr 0.9.5, what it calls in return and what it promises the developer.

## Manifest (`herdr-plugin/herdr-plugin.toml`)

| Field | Value | Requirement |
| --- | --- | --- |
| `id` | `specforge` | R10 |
| `name` | `SpecForge` | FR-012 (shown in the marketplace) |
| `version` | `0.1.0` (raised with each change to the plugin) | FR-012 |
| `min_herdr_version` | `"0.9.5"` | FR-003 |
| `description` | One line: opens SpecForge's Neovim dashboard for the project, in its own tab | FR-012 |
| `platforms` | `["macos"]` | FR-003 |
| `[[actions]]` | `id = "open"`, `title = "Open SpecForge"`, `contexts = ["workspace"]`, `command = ["sh", "bin/open"]` | FR-004 |
| `[[panes]]` | `id = "dashboard"`, `title = "SpecForge"`, `placement = "tab"`, `command` = `nvim -c "lua …"`, running `:SpecForge` if it exists and otherwise putting the "not installed" message in the buffer (R6) | FR-004, FR-008 |

The manifest declares nothing else: no `[[build]]`, `[[startup]]`, `[[events]]`, `[[link_handlers]]` or `[[keys.command]]`. The last is ignored in a manifest anyway (R5).

## Key block (README; the developer adds it to their Herdr `config.toml`)

```toml
[[keys.command]]
key = "prefix+f"
type = "plugin_action"
command = "specforge.open"
description = "SpecForge"
```

The developer applies it with `herdr server reload-config`. The response MUST say `status: applied` and list no diagnostics.

## Action `specforge.open`: behaviour

Input: `HERDR_PLUGIN_CONTEXT_JSON` (`workspace_id`, `workspace_cwd`) and `herdr api snapshot`.

1. If `nvim` is not on `PATH`, show the notification "SpecForge needs Neovim 0.10 or newer" and stop. (FR-008)
2. Take the lock (`$HERDR_PLUGIN_STATE_DIR/open.lock`, a `mkdir` lock). If it is held and less than 10 s old, stop silently. (R3)
3. Resolve the repository root from the focused workspace (R4). If there is no workspace or no folder, or the folder is not in a Git repository, show "SpecForge needs a workspace in a Git repository" and stop.
3a. **Registered?** The root is registered when SpecForge's record file `stdpath('state')/specforge/projects/<sha256(root)>.json` exists. Computed with `vim.fn.stdpath('state')` and `vim.fn.sha256`, as `lua/specforge/registry.lua` does, on the canonical path. If the root is not registered, the **target workspace** is the focused workspace: go to step 5, and never create or focus another workspace (FR-009, Constitution V). If it is registered and the root folder is missing, show "The main checkout <path> is missing" and stop.
4. Registered projects only: find the main workspace (`checkout_path` is the root and `is_linked_worktree` is false; for a workspace without provenance, Git in its first pane's folder decides, R4). If there is none, run `herdr workspace create --cwd <root> --label <repo name> --focus`. This is the target workspace. (Q2)
5. If the focused pane is the target workspace's SpecForge pane, stop: it is already shown (D2). Otherwise, for each pane in the target workspace labelled `SpecForge`, run `herdr plugin pane focus <pane_id>`. On the first answer with `plugin_id = specforge` and `entrypoint = dashboard`, show its tab with `herdr workspace focus <target>` (only when the target is not the focused workspace) and `herdr tab focus <tab_id>`, because the TUI's view does not follow `plugin pane focus` (D1). That ends the action. (FR-005, R3)
5a. **Ownership forgotten, or a leftover after a restart** (R12, D4): Herdr answers `plugin_pane_not_found` both for a live pane after an unlink and relink (or a reinstall) and for a pane restored after a restart. A live pane keeps its `terminal_id`; a restored one gets a new one. So:
   - a pane recorded in `panes.json` with the **same** `terminal_id` is the plugin's live pane: it is shown as in step 5;
   - a pane recorded with a **different** `terminal_id` is a leftover;
   - a pane that isn't recorded is left alone.

   A leftover is closed with `herdr tab close <tab_id>`, but only when all of these hold:
    - its label is `SpecForge`;
    - its tab is named `SpecForge`;
    - its tab holds just that one pane.
   Otherwise the pane is left alone.
6. Otherwise run `herdr plugin pane open --plugin specforge --entrypoint dashboard --placement tab --workspace <target ws> --cwd <root or focused cwd> --focus`, then `herdr tab rename <new tab> SpecForge`. (FR-004, R2)
7. Release the lock.

Every Herdr call goes through `$HERDR_BIN_PATH`. Herdr prints a result as JSON on stdout and an error as JSON on stderr, with exit status 1. Snapshot text is untrusted (Constitution V): the action uses only IDs, paths and labels, and compares paths after resolving symlinks.

## The plugin's effects (what the README lists, FR-010)

The plugin runs only these:
- `sh`
- `nvim --clean --headless -l` (its own script)
- `nvim` (the developer's configuration, in the pane)
- `git rev-parse` (read-only)
- `herdr api snapshot`
- `herdr workspace create`
- `herdr plugin pane focus`
- `herdr workspace focus` (only when the target workspace is not the focused one; D1, D2)
- `herdr tab focus` (D1)
- `herdr plugin pane open`
- `herdr tab rename`
- `herdr tab close` (restored leftover SpecForge tabs only)
- `herdr notification show`

It uses no network. Under `HERDR_PLUGIN_STATE_DIR` it writes only its lock folder and `panes.json` (pane ID → terminal ID of the panes it opened; D4). It reads SpecForge's registry, but never writes to it. It never sends input to an agent, labels a workspace, or creates a workspace for an unregistered repository.

## Guarantees

- **G1 — one tab per project:** a key press never leaves a project with two SpecForge tabs, as long as the developer has not renamed them. This includes leftovers restored after a restart (step 5a).
- **G2 — the same session:** a key press with a SpecForge tab present focuses that tab, and the Neovim process is the same one.
- **G3 — the mod is untouched:** nothing under `herdr-app/` changes. (FR-011)
- **G4 — the core is unchanged except for one guard:** SpecForge's Lua code needs no change for the plugin itself. Dogfooding finding D3 added `judgelock.lua`, so that the several SpecForge Neovims that per-project tabs bring run only one judge between them. (R7, FR-007, verification.md D3)

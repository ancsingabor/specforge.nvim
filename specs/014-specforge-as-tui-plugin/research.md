# Research: SpecForge as a Herdr TUI Plugin

**Feature** 014-specforge-as-tui-plugin · **Date** 2026-12-15

Sources:
- Herdr's own documentation at tag v0.9.5: `plugins.mdx`, `marketplace.mdx`, `socket-api.mdx` and `cli-reference.mdx` (raw files from `herdrdev/herdr`).
- `herdr … --help` on the installed binary.
- Live probes against Herdr 0.9.5, run as a headless `herdr server` under a temporary HOME with all `XDG_*` folders isolated, as `tests/herdr_live.sh` does. The maintainer's own session was never touched.

The probe plugin had one action, one tab pane and a `[[keys.command]]` block.

## R1 — Herdr TUI plugin interface (Constitution VII)

**Decision**: build on plugin v1 as Herdr 0.9.5 ships it. The manifest is `herdr-plugin.toml`, with the required fields `id`, `name`, `version` and `min_herdr_version`, plus `description` and `platforms`. The plugin uses one `[[actions]]` entry and one `[[panes]]` entrypoint. No `[[build]]`, `[[startup]]`, `[[events]]` or `[[link_handlers]]`.

**Confirmed live**:
- `herdr plugin link <dir>` registers the plugin and reports the parsed manifest. `herdr plugin list --json` shows it as enabled.
- The action's environment holds `HERDR_BIN_PATH`, `HERDR_SOCKET_PATH`, `HERDR_PLUGIN_ROOT`, `HERDR_PLUGIN_STATE_DIR`, `HERDR_WORKSPACE_ID`, `HERDR_TAB_ID` and `HERDR_PANE_ID`. It also holds `HERDR_PLUGIN_CONTEXT_JSON`, with these fields:
  - `workspace_id`, `workspace_label` and `workspace_cwd`
  - `tab_id`
  - `focused_pane_id` and `focused_pane_cwd`
  - `invocation_source`
- Actions run in the plugin folder.
- Pane commands run in the pane's `--cwd`, not in the plugin folder. A relative `sh pane.sh` therefore fails at once and the tab disappears. Pane commands must use `$HERDR_PLUGIN_ROOT`.
- **Rationale**: this is the TUI's published extension surface. The whole Herdr CLI is the plugin API, so the plugin needs nothing that SpecForge does not already use.

## R2 — Tab placement keeps the session (FR-005, clarification Q1)

**Decision**: open the dashboard with `herdr plugin pane open --plugin specforge --entrypoint dashboard --placement tab --workspace <main ws> --cwd <project root> --focus`. Then rename the new tab to `SpecForge` with `herdr tab rename`.

**Confirmed live**:
- `placement = "tab"` creates a new tab, with a pane labelled by the entrypoint's `title`.
- While another tab or workspace is focused, the pane's process keeps running (checked with `pgrep`).
- With `--workspace w1 --focus`, issued while `w2` is focused, Herdr switches to `w1`.
- When the pane's command exits, its tab closes.

**Alternatives considered**: popup (has no pane ID, closes when its command exits, so there is no session to return to); zoomed or split (changes the agents' layout). Both were rejected in clarification Q1.

## R3 — Finding the project's existing SpecForge tab (FR-004, FR-005, clarification Q2)

**Finding**: a second `plugin pane open` always creates a second tab (seen live: `t2`, then `t3`). So the plugin must find the existing pane itself. Plugin ownership is **not** shown in `pane list`, `pane get` or the snapshot. However, `herdr plugin pane focus <pane_id>`:
- focuses a plugin-owned pane across workspaces and tabs. Seen live: called from `w2`, it switched to `w1` and to the `SpecForge` tab;
- reports its `plugin_id` and `entrypoint`;
- fails with `plugin_pane_not_found` for any other pane.

**Decision**: the plugin keeps no state. On each press it reads `herdr api snapshot` and looks in the project's main workspace (R4) for panes labelled `SpecForge`. It tries `plugin pane focus` on each one, and accepts the first that answers with `plugin_id = specforge` and `entrypoint = dashboard`. Only if none answers does it open a new tab.

**Rationale**: like 004, the plugin re-reads Herdr each time and keeps no record of its own that could go stale (Constitution III). Uninstalling leaves nothing behind. A pane the developer renamed is not found, so a second tab opens. This is an accepted limitation, stated in the README.

**Alternatives considered**: a state file in `HERDR_PLUGIN_STATE_DIR` mapping the project to the pane's `terminal_id`. It works, but it adds a file to keep in sync, while the snapshot already holds the facts. Matching on the pane's `cwd` was rejected, because the cwd can follow Neovim's `:cd`.

**Double press**: two quick presses could both find no tab and open two. The action takes a lock: a `mkdir` lock folder under `HERDR_PLUGIN_STATE_DIR`, removed on exit and treated as stale after 10 s. Herdr creates this folder for every plugin.

## R4 — The project and its main checkout's workspace (clarification Q2)

**Finding**: snapshot workspaces carry `worktree` provenance, even when the workspace was made with a plain `workspace create --cwd`. Live:
- `w1`: `checkout_path` is `…/repoA`, `is_linked_worktree` is false and `repo_root` is `…/repoA`.
- `w2`: `checkout_path` is `…/repoA-001`, `is_linked_worktree` is true and `repo_root` is `…/repoA`.

*Corrected at implementation:* a workspace gets this provenance only once its repository has a linked worktree. A plain `workspace create` in a repository without one has no `worktree` field, nor does a plain workspace reopened on a worktree folder. For such a workspace, the plugin asks Git in its first pane's folder: it is the main checkout when `--show-toplevel` and the parent of `--git-common-dir` both resolve to the root.

Paths may be given with or without the `/private` prefix (`/tmp` and `/private/tmp`). They must be compared after resolving symlinks, as 005's `canonical` does.

**Decision**:
1. Find the project root.
   - Normally it is the focused workspace's `worktree.repo_root`.
   - If the workspace has no provenance, the plugin runs `git rev-parse --path-format=absolute --git-common-dir` in the context's `workspace_cwd`. This is the read-only Git call 005 already uses. The root is the parent folder of the common dir.
2. Find the main workspace: the workspace whose `checkout_path` equals the root and whose `is_linked_worktree` is false.
3. If there is none, create one with `herdr workspace create --cwd <root> --label <repo name> --focus`. SpecForge never labels the main checkout's workspace (005 FR-010), and this keeps to that.
4. If the root folder does not exist (010's missing main checkout), the plugin shows a notification and stops.

**Registered or not** (added after `/speckit-analyze`, findings I2 and I3): the plugin reads SpecForge's registry without writing to it. A project is registered when its record file `stdpath('state')/specforge/projects/<sha256(canonical root)>.json` exists (`lua/specforge/registry.lua`). `nvim --clean` keeps the default `stdpath('state')`, so the action sees the same registry as the developer's Neovim.
- A **registered** project goes through its main workspace, which is created if missing.
- An **unregistered** repository gets its SpecForge tab in the focused workspace. No workspace is created or focused. The dashboard there shows "This folder is not a registered Spec Kit project: press a to register it" (012 R4).

This keeps Constitution V: the plugin opens workspaces only for user-approved projects.

## R5 — Key binding (FR-004, clarification Q3) → spec correction

**Finding**:
- A `[[keys.command]]` block inside `herdr-plugin.toml` is **ignored**: the parsed manifest leaves it out, and no warning is given.
- In the user's `config.toml`, `[[keys.command]] key = "prefix+f", type = "plugin_action", command = "specforge.open"` is accepted: `herdr server reload-config` reports `status: applied` with no diagnostics. A wrong `type` is reported in `diagnostics`.
- `prefix+f` is not bound in the 0.9.5 default key map.
- The Herdr TUI has no command palette for plugin actions. Without a key, the action can only be run from a shell with `herdr plugin action invoke specforge.open`.

**Decision**:
- The plugin ships no binding. The README gives the five-line block to add to `config.toml`, with `prefix+f`, and `herdr server reload-config` to apply it.
- If the developer already uses `prefix+f`, their binding stays. They pick another key in the same block.
- This was foreseen in the spec's Assumptions after Q3. FR-002 still forbids the plugin from editing the config.

**Spec correction** (recorded in spec.md): FR-004's "default key bound to it" becomes "the default key `prefix+f`, which the README's block binds". SC-001 counts that block as the one documented step after install.

## R6 — Language and prerequisite checks (FR-008)

**Decision**: the action is a short POSIX `sh` entry, `bin/open`.
- If `nvim` is not on `PATH`, it shows a Herdr notification and stops, because nothing else can run then.
- Otherwise it runs `nvim --clean --headless -l lua/open.lua`. That Lua script parses the snapshot with `vim.json` and makes the Herdr CLI calls through `HERDR_BIN_PATH`.
- The pane entrypoint runs Neovim with the user's own configuration, in the project root:

```
nvim -c "lua if vim.fn.exists(':SpecForge') == 2 then vim.cmd('SpecForge') else <put the message in the buffer> end"
```

  When SpecForge is missing, the tab stays open and shows the message inside Neovim. Nothing is checked before Neovim starts.

  *Corrected at implementation:* the planned Vimscript form, `if exists(':SpecForge') == 2 | SpecForge | else | echo '…' | endif`, does not work. `:SpecForge` takes the rest of the line (`| else …`) as its argument, and an `echo` is hidden by Neovim's intro screen. Q-live-014 caught both problems.

**Rationale**:
- Neovim (0.10+) is already SpecForge's runtime and a stated prerequisite, so `nvim -l` adds no dependency. `jq`, Node and Python were rejected because none of them is guaranteed.
- Checking SpecForge inside the real Neovim avoids 012's 15 s headless check and its false "not installed" when a plugin manager is slow (012 N2). This is the spec's slow-configuration edge case.
- Errors that happen before Neovim starts go to `herdr notification show`, because the action has no screen of its own.

## R7 — SpecForge inside a plugin pane (FR-007)

**Finding**:
- The pane's environment has `HERDR_SOCKET_PATH`, which `herdr.lua` reads first. So the dashboard talks to the same Herdr server.
- It has `HERDR_PANE_ID`, which 004's `agents.build` already uses to leave out SpecForge's own pane.
- The pane is a normal Herdr pane (`plugins.mdx`: "Split, tab, zoomed, and overlay plugin panes are normal Herdr panes"). So the inbox, answering, the judge and `n`/`A`/`x` work as in a pane opened by hand.
- The `HERDR_PLUGIN_*` variables are passed on to Neovim. SpecForge ignores them. Agents start in their own panes through `agent.start`, so the variables do not reach them.

**Decision**: no change to SpecForge's Lua code is needed. Q-live-014 confirms the environment, and dogfooding (SC-004) confirms the actions.

## R8 — Install, update, removal and the marketplace (FR-002, FR-012, US2, US3)

**Findings**:
- `herdr plugin install` accepts GitHub shorthand only (`owner/repo[/subdir]`, optional `--ref`). So `ancsingabor/specforge.nvim/herdr-plugin` installs the plugin folder alone.
- `uninstall` unregisters the plugin. Herdr keeps the plugin's config and state folders, which it created at install, and removes old managed checkouts later by itself.
- The marketplace lists a public, non-fork, non-archived repository that has the topic `herdr-plugin` and a manifest whose required metadata can be parsed, on its default branch. There is no review, the index refreshes every 30 minutes, and no preview image is required.
- The repository already carries `herdr-mod` for 012. GitHub allows several topics.

**Decision**:
- Development and Q-live use `herdr plugin link`.
- The GitHub install, update and uninstall are checked in dogfooding. This needs either a pushed branch (`--ref 014-specforge-as-tui-plugin`, only if the maintainer agrees to push it) or the merge to `main`. The maintainer chooses at dogfooding.
- The `herdr-plugin` topic is added only after acceptance (FR-012).
- SC-003 ("configuration and plugin list as before") is measured on `config.toml` and `plugins.json`. The per-plugin state and config folders are Herdr's own and are excluded, as the docs describe.

## R9 — Remote sessions → spec correction

**Finding**: in the Herdr TUI, workspaces have no machine of their own. With `herdr --remote`, the whole server runs remotely, and plugins run there too. `--machine` only sends single CLI commands to a saved SSH machine. Nothing in the plugin context says "remote", so the plugin cannot detect it.

**Decision**: drop the "refuse remote workspaces" behaviour, because there is no TUI equivalent of a remote space. Remote sessions stay out of scope and unchecked (the README says so).

**Spec correction** (recorded in spec.md): FR-009 no longer names remote workspaces, and the remote edge case says the plugin runs wherever the Herdr server runs, and that remote sessions are not checked.

## R10 — Identity and placement in the repository (FR-001, FR-003, FR-011)

**Decision**:
- The folder is `herdr-plugin/`, next to `herdr-app/`.
- The plugin `id` is `specforge`, so the qualified action is `specforge.open`.
- `min_herdr_version` is `"0.9.5"`, the only version checked, and `platforms` is `["macos"]`.
- The `herdr-app/` folder is not touched. Q-live-012 and the 012 recipe check show that the mod is unchanged (SC-005).

## R12 — After a Herdr server restart (added after `/speckit-analyze`, finding U1)

**Confirmed live**: stopping the server ends the pane's process. After a restart, Herdr restores the tab and the pane, still labelled `SpecForge`. However, `herdr plugin pane focus` now answers `plugin_pane_not_found`, and no process from the old pane is running.

**Decision**: the action treats such a pane as a leftover and closes its tab, but only when all of these hold:
- the pane is labelled `SpecForge`;
- the tab is named `SpecForge`;
- the tab holds just that one pane.

Then it opens a fresh tab, so a project never shows two SpecForge tabs. Any other pane is left alone. Q-live-014 checks this with an isolated server restart.

**Alternative considered**: leaving the leftover tab in place. It is harmless, but it breaks "one SpecForge tab per project" after every restart.

## R11 — Numbering

VISION.md lists 014 as this slice and renumbers Evidence Hooks & Completion Gate to 015 (FR-015). 013 is merged on `main`, so there is no branch conflict.

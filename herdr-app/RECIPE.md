# SpecForge

SpecForge is a Neovim plugin that coordinates Spec Kit projects: one dashboard shows every registered repository, its worktrees, its features and the agents working on them. This mod opens that dashboard in a pane of the current space with one key, `cmd-shift-s`, or the palette entry "SpecForge". Press the key again to put the pane away; press it once more to bring back the same Neovim session.

![SpecForge](preview.png)

## Adding it (for the app's agent)

**Stop first.** Before you check, copy or merge anything, send the person a message of its own that says the following, then wait until they say to go ahead. Do not fold it into your final summary.

- The mod runs programs: `nvim` (to check that Neovim and SpecForge are installed, and to run `nvim -c SpecForge` in the pane) and `hc run` (to start that pane). It reads no file outside Neovim's own SpecForge setup and uses no network. The checks and the pane run the person's own Neovim configuration.
- SpecForge itself, in the pane, reads the registered repositories and, every 3 seconds, the app's list of agents from herdr-core (`hc ls`, `hc get`). It changes nothing in the app.
- Agents that run in the Herdr app show in SpecForge's dashboard read-only, under their features. SpecForge's inbox, answering, its judge and its feature workspaces need the Herdr TUI; with only the app, those actions say so instead of acting.

Once they agree, check the prerequisites, in order. If one fails, stop, name it, and change nothing:

1. `herdr-app --version` is 0.1.21 or newer.
2. `nvim --version` is 0.10 or newer.
3. `nvim --headless -c "if exists(':SpecForge') != 2 | cquit | endif" -c q` exits 0. This shows SpecForge is installed in that Neovim (see SpecForge's README to install it).

Then follow the guide's steps:

1. Copy `mods/specforge/` into the app's `mods/` folder. Do not overwrite a folder that exists; if the name is taken, ask.
2. Merge `keys.json` into the app's `keys.json`: it binds `cmd-shift-s` to `mod.open:specforge` in the `global` section. If `cmd-shift-s` is already bound, ask before replacing it; if the person keeps their binding, say that SpecForge is still in the palette.
3. Run `herdr-app check <app home>/mods/specforge` and fix until it passes.

### Upgrade

Replace the app's `mods/specforge/` with the new one, then run `herdr-app check` again. The key stays.

### Remove

First find the SpecForge panes still running: the terminals in `hc ls --json` whose `hc get <t> --json` labels include `specforge.launcher`. A hidden one has no pane and, once the mod is gone, no key to show it. Tell the person which there are and ask what to do with each: show it (`herdr-app do terminal.keep '{"terminal":"<t>","place":"right"}'`) so they can quit Neovim there (`:q`), or end it (`hc kill <t>`, which discards unsaved buffers). Do neither without their go-ahead.

Then delete the app's `mods/specforge/`, the empty `data/specforge/` the app may have made for it, and the `global` key whose action is `mod.open:specforge`.

## What you see

Nothing of its own: the mod has no panel. `cmd-shift-s` (or "SpecForge" in the palette) opens a pane on the right of the focused pane, running SpecForge's Neovim dashboard. The pane starts in the focused pane's folder, so the dashboard's cursor lands on that repository (or its worktree row). In a folder that is not a registered Spec Kit project, the dashboard's header says so and how to register it. The app sizes the pane as it sizes any split.

## How it behaves

The key opens the mod as an invisible 1×1 popup. It does one toggle, then closes itself:

- **No SpecForge pane in this space:** it checks that `nvim` runs and that SpecForge is installed (the second check once per app session), then starts `nvim -c SpecForge` with `hc run --bg`. It gives the terminal the app's `herdr.space` and `herdr.tab` labels, so the app shows it at once as a split on the right of the focused tab, and the label `specforge.launcher=<space id>`, so it can find it again.
- **The pane is shown:** `terminal.park` puts it away. Neovim keeps running, with its buffers and cursor.
- **The pane is parked:** `terminal.keep` shows it again on the right of the focused pane. It is the same Neovim process.

Each space has its own SpecForge pane, found by its label. Switching space and pressing the key opens or toggles that space's pane; the other space's pane is not touched. Quitting Neovim ends the terminal and closes the pane; the next key press starts a new one.

It posts a warning notification instead of opening a pane when Neovim does not run ("Neovim was not found; SpecForge needs 0.10 or newer"), when SpecForge is not installed in it ("SpecForge is not installed in Neovim; see RECIPE.md"), when the focused space is on another machine ("SpecForge supports spaces on this computer only"), or when `hc run` fails.

## Built from

- `mods/specforge/mod.json`: `place: "none"`, an invisible popup overlay (`width: 1`, `height: 1`, `frame: "none"`), and the palette entry "SpecForge" (`mod.open {name: "specforge"}`).
- `mods/specforge/main.js`: about 70 lines. It uses `focused()`, `spaces()` and `terminals()` to find the space and its launcher, `exec("nvim", …)` for the two checks, `hc(["run", …])` to start the pane, `run("terminal.park" | "terminal.keep")` to toggle it, `notify` for warnings, and `closeOverlay(props().overlay)`. `init` returns at once while `checking()` is true.
- `keys.json`: `{ "global": { "cmd-shift-s": "mod.open:specforge" } }`.

## Watch out

- Each toggle ends with at most one `run`, then `closeOverlay`. A command that moves focus drops the popup, so nothing can follow it; this is why the pane is started with `hc run` and the app's labels, not with `pane.split`.
- Shown and parked are told apart by the app's `herdr.space` label on the terminal: `terminal.park` removes it and `terminal.keep` restores it.
- The SpecForge check looks for the `:SpecForge` command, not `require('specforge')`: Neovim exits 0 when a `-c "lua …"` command fails, and lazy-loaded plugins are not on the path until used.
- The mod never closes or kills a terminal. Only quitting Neovim ends the pane.
- Spaces on another machine are refused: SpecForge and its registered projects live on this computer.
- The checks and the pane run the person's full Neovim configuration. A plugin manager that installs missing plugins at start-up may use the network, and a start-up slower than 15 seconds makes the check report SpecForge as not installed.
- If the space's SpecForge pane is shown in another tab, the first press hides it there; the second brings it to the focused tab.
- A hidden SpecForge keeps running and keeps reading herdr-core every 3 seconds. Quit Neovim (`:q`) in the pane to end it.

## Done when

- `herdr-app check <app home>/mods/specforge` passes.
- In a space on a registered Spec Kit repository, `cmd-shift-s` opens SpecForge's dashboard on the right with the cursor on that repository; pressing it again hides the pane and leaves the other panes as they were; pressing it once more brings back the same Neovim (same buffers).
- In a space on an unregistered folder, the dashboard shows the one-line notice.
- In a second space, the key opens that space's own SpecForge pane, and the first space's pane is unchanged.
- With `cmd-shift-s` already bound before adding, the binding is kept and SpecForge is reachable from the palette.
- After removal, the app's configuration folder matches its state before the add, and no terminal with the `specforge.launcher` label is left unless the person chose to keep it.

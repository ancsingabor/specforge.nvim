# Verification: SpecForge Mod for the Herdr App

**Feature** 012-specforge-mod-for-herdr · [Specification](spec.md) · [Tasks](tasks.md)

## T001 live check

**Date** 2026-12-11. Herdr app 0.1.21 with herdr-core `hc` 0.1.23. The app ran under an isolated `HERDR_APP_HOME`, with `HC_SESSION=sf012app` and scratch `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME` and `XDG_RUNTIME_DIR`. The app followed `HC_SESSION`: its core's socket was in the scratch runtime folder, and no default core was created. A throwaway mod `probe` was opened with `herdr-app do mod.open --name probe`, and the results were read with `herdr-app ls`, `herdr-app shot` and `hc get`. At the end the app was quit, the test terminals were killed, and `hc server stop` was run for `sf012app` only (`{"stopped":true}`, socket removed).

| Item | Result |
| --- | --- |
| How the mod gets the new terminal's address after `run("pane.split", …)` | **Not usable.** `run` returns `null`. `pane.split` moves focus, which drops the popup, so code after it does not reliably run: the probe's log write never finished. **Design change:** start the terminal with `hc(["run", "--bg", "--json", "--no-parent", "--cwd", cwd, "--label", "herdr.space=<space>", "--label", "herdr.tab=<tab>", "--label", "specforge.launcher=<space>", "--", "nvim", "-c", "SpecForge"])`. Its JSON gives the address (`{"address":"t4",…}`). Because of the `herdr.space` and `herdr.tab` labels, the app shows it at once as a split on the right of that tab, with no focus change (the guide's "a terminal with those labels shows up there"). No `pane.split` and no separate `hc label`. |
| `hc run --bg` and then `terminal.keep` | Fails for a fresh terminal: the app logs `no running terminal "t3"` because it has not seen the terminal yet. The adoption labels above avoid this race. |
| The new terminal starts in the focused pane's folder | **Yes**, given explicitly: `--cwd focused().cwd`. `focused().cwd` was the space's folder, and the pane header showed it. (`pane.split` with `argv` also started in that folder.) |
| `terminal.park` then `terminal.keep {place: "right"}` keep the same process | **Yes.** `hc get t3 --json` showed `pid` 64711 before the park, while parked and after the keep. Parked, the terminal has no pane, and `herdr.space` and `herdr.tab` are removed from its labels; `specforge.launcher` stays. After the keep, both come back. |
| Shown or parked, as the mod sees it | `terminals()` labels: `herdr.space` present means shown, absent means parked. |
| An invisible popup mod can run these commands from `init`, then `closeOverlay` | **Yes**, when the command is the last thing it does. A synchronous `run("terminal.park", …)` or `run("terminal.keep", …)` followed by `closeOverlay(props().overlay)` worked twice in a row (hide, then show). Async work (`exec`, `hc`) before the final `run` also worked. |
| `hc(["label", t, "specforge.launcher=<space>"])` shows in `terminals()[i].labels` | **Yes.** The probe found its launcher with `terminals().find(t => t.labels["specforge.launcher"] === focused().space)`. (Labels set through `hc run --label` show the same way.) |
| Quitting Neovim | Ends the terminal and closes its pane (`ZQ` in t4: gone from `herdr-app ls` and `hc ls`). |
| Extra finding: the SpecForge load check | `nvim --headless -c "lua require('specforge')" -c q` **exits 0 even when the module is missing** (E5108 only on stderr). With lazy.nvim, `require` also fails until the plugin loads. The check that works is `nvim --headless -c "if exists(':SpecForge') != 2 \| cquit \| endif" -c q`: it exited 0 with the maintainer's configuration and 1 with `--clean`. |

**Gate result:** two items failed as designed (the address from `pane.split`, and the SpecForge check). Research R3 and R6, the [mod contract](contracts/mod-launcher.md), the [data model](data-model.md) and tasks T005 and T007 were updated with the replacements above before T006.

## T020 gallery listing checklist

| Item | Result |
| --- | --- |
| `herdr-app/` has `mods/specforge/` and `keys.json` | **Pass**: `mods/specforge/{mod.json, main.js}` and `keys.json` (`{ "global": { "cmd-shift-s": "mod.open:specforge" } }`). `herdr-app check` writes `gpui-kit.d.ts` and `jsconfig.json` into the mod folder; `.gitignore` keeps them out. |
| `RECIPE.md` has the guide's sections in order | **Pass**: name, paragraph, `![SpecForge](preview.png)`, then Adding it (with Upgrade and Remove), What you see, How it behaves, Built from, Watch out, Done when. |
| `preview.png` is present | **Pending**: taken with `herdr-app shot` during the maintainer's dogfooding (T019, T022). |
| `herdr-app check` passes | **Pass** (`check passed: herdr-app/mods/specforge`, 2026-12-11). |
| Publication step recorded | **Merge follow-up**: `docs/releasing.md` is not on this branch (it is 011's). When 011 and 012 meet, add to it: "add the GitHub topic `herdr-mod`, then check herdr.dev/mods within the hour". |

## T021 validation run

**Date** 2026-12-11, on the working tree based on 304e50c (this branch, uncommitted 012 implementation).

- **Offline suites** (`tests/offline.sh`): all pass. Observer 29, reader 54, agents 26 (H1–H4 new), workspaces 20 (P6 new), inbox 11, waiting 13. H1–H4 also passed three times in a row on their own.
- **Live suite** (`tests/herdr_live.sh`): Q-live-005 to 008 and **Q-live-012** ok against Herdr 0.9.5 and hc 0.1.23 (`HC_SESSION=sfq012`, temporary `XDG_RUNTIME_DIR`). With no core, three dashboard polls started none; the labelled fake agent showed under `001-x` as working and then blocked, marked `app`, counted in the feature's roll-up and absent from the inbox. The test core was stopped and no default core exists.
- **Mod check** (§4): `herdr-app check herdr-app/mods/specforge` exits 0.
- **Recipe walk-through** (§5), run by hand from RECIPE.md in an isolated app (fresh `HERDR_APP_HOME`, `HC_SESSION=sf012v`, scratch `XDG_*`, a scratch Neovim config loading SpecForge from this worktree, with a scratch registry):
  - prerequisites: `herdr-app 0.1.21`, `NVIM v0.12.2`, the `:SpecForge` check exits 0;
  - add: `mods/specforge/` copied (none existed), `cmd-shift-s` merged into `global` (it was unbound), check passes, `herdr-app status` shows no errors;
  - `mod.open:specforge` (the key's action) in a space on a registered repository: a SpecForge pane opened on the right in the repository's folder, cursor on the project row (6,1). Again: parked, same pid 35686. Again: shown, same pid;
  - a second space on the repository's linked worktree: its own pane; the project expanded, cursor on the worktree row (10,1). The first space's pane was unchanged (pid 35686, live);
  - a space on an unregistered folder: "This folder is not a registered Spec Kit project: press a to register it";
  - quitting Neovim (`ZQ`) closed that pane;
  - remove: `keys.json` equal to the original (as JSON). The only other leftover is an empty `data/specforge/` that the app made; the recipe's Remove now names it. The other differences are files the app rewrites (`shared.json`, `view.json`, `window.json`, `seen.json`, telemetry, the shipped `sheet-pane` mod's generated files).

**Deviations**

- The walk-through was done by hand from the recipe, not by the app's own agent; SC-001, SC-003 and SC-004 (the agent states what the mod runs before changing anything, keeps a pre-bound `cmd-shift-s` and says so) remain for the maintainer, with the agent, at T022. The key itself was not pressed; its action was run with `herdr-app do mod.open --name specforge`.
- **Isolation slip, found and fixed during this run.** In the first two opens, Neovim in the test pane connected to the maintainer's real Herdr TUI. The test core had been started without `HERDR_SOCKET_PATH`, and terminals take the core's environment, so SpecForge used the default `~/.config/herdr/herdr.sock`. The dashboard only subscribed and read the snapshot: the scratch state has no audit log and no reply rules, and no action was sent. Both test terminals were killed at once. The rerun pinned `vim.g.specforge.herdr_socket` to a scratch path in the test Neovim config and showed "Herdr: unavailable". The validation guide's prerequisites now describe this.

## T022 dogfooding (maintainer, real app)

**Date** 2026-12-11. The maintainer's real Herdr app (first run, 0.1.21), with the Herdr TUI 0.9.5 running beside it. Neovim loaded SpecForge from this worktree for the session (lazy.nvim `dir`, reverted afterwards).

| Check | Verdict |
| --- | --- |
| Install by the app's agent from the recipe (SC-001) | **Partial, fixed.** The agent (Claude Code in a space on SpecForge's repository) checked the prerequisites, copied the mod, added `cmd-shift-s` and ran `herdr-app check`; the installed `main.js` and `mod.json` match the branch. But it told the person what the mod runs only in its final summary, after the copy (FR-002). RECIPE.md now makes the notice a stop: a message of its own, then wait for the person's go-ahead; the contract's recipe obligation says the same. |
| `cmd-shift-s` opens SpecForge on the right, cursor on SpecForge | **Pass.** Cursor on the `specforge` row (12:1); the header showed the TUI live with its agents. |
| Hide and show bring back the same session (SC-002) | **Pass.** Buffers, cursor, `gs`, `K` and selections kept; one launcher terminal (t4, pid 41553) across the toggles. |
| Opening a spec from the dashboard in the pane | **Pass.** Files opened in the pane; `gs` and `K` work. |
| `:qa`, then the key starts a new pane | **Pass.** |
| An app agent shows live under its feature, marked `app` (SC-006) | **Pass after a fix.** First it counted as outside registered projects: herdr-core's `cwd` is where the terminal's shell started (`~`), and the agent ran in `~/Munka/specforge` after a `cd`. `hcore.records` now takes `foreground.cwd` from `hc get` as `foreground_cwd`, which Feature 004 prefers; H1 covers it. Then: `Agent claude-code (pane app:t3)  done · app  [by current feature]` under 005, and in a space on the 012 worktree `Agent claude-code (pane app:t6)  done · app  [by branch]` beside the TUI agent `Agent claude (pane wW:p1)  idle  [by tag]`. |
| `f` on an app agent refuses | **Pass.** The message is cut off in a narrow pane but readable under Messages; a shorter wording is noted for Review 1. |
| A space on an unregistered folder | **Pass.** `~/Downloads`: its own SpecForge pane with the notice line; the specforge space's pane unchanged. |
| Recipe re-run with the stop-first fix and a taken key (SC-001, SC-003) | **Pass.** Isolated app home with `cmd-shift-s` bound to `layout.toggle`. The agent read the recipe and the mod, sent the notice as a message of its own and waited; it named the taken key and offered replace or keep. On "keep": the mod copied, `keys.json` unchanged, `herdr-app check` passes, and the palette entry "SpecForge" opens the pane. (`cmd-shift-p` did nothing in that window only because the test home's hand-written `keys.json` lacked the app's defaults; not a mod issue.) The agent also opened the mod three times in the running window on its own; harmless, noted. |
| Preview image (T019) | `herdr-app/preview.png` taken in an isolated demo app on a throwaway project under `/private/tmp/specforge-demo`: a fake agent working on `002-export-csv`, and SpecForge showing it `working · app` under the feature. No personal paths or projects. |
| Ten opens with the cursor on SpecForge (SC-001 of US1) | Kept open: the maintainer uses `cmd-shift-s` in daily work after the merge and reports any open that lands elsewhere. |

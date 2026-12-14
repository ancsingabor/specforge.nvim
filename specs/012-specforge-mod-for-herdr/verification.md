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
| `preview.png` is present | **Pass**: taken with `herdr-app shot` in an isolated demo app (T019; see T022 dogfooding). |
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

## Independent Review 1

**Reviewer:** an independent agent with no part in writing the slice, judging only against the 012 documents, the constitution and the code. It ran headless with HOME and every XDG folder pointed at scratch folders, HERDR_* and HC_* unset, and no network. It did not run `herdr`, `herdr-app`, `hc` or `tests/herdr_live.sh`, did not open the app, connected to no Herdr or herdr-core socket, and left the repository unchanged. Q-live-012 and the mod's live behaviour were judged from the code and the T001, T021 and T022 records. One scratch probe (P-A) ran `tests/reader.lua` with an inherited `HC_SOCKET` pointing at a scratch listener and a logging fake `hc` first on PATH. `herdr-app/preview.png` shows no personal paths or projects.

**State reviewed:** `df9b0d0`, clean tree. `tests/offline.sh` exited 0 with the deny profile active: observer 29, reader 54, agents 26, workspaces 20, inbox 11, waiting 13; 153 of 153 passed.

**Requirements:**
- FR-001, FR-002, FR-004, FR-005, FR-007 to FR-009, FR-013, FR-014, FR-016 met. FR-002: see L5 for what the notice leaves out.
- FR-003 met, with a caveat: the upgrade was never run; removal was not re-run after `data/specforge/` was added; parked launchers survive removal (S3).
- FR-006 met in the recipe; at run time the mod checks only that `nvim` runs, not its version (L3).
- FR-010 met for the mod itself (no `fetch`, no file access, only `nvim` and `hc run`); see N2 on the user's Neovim config.
- FR-011 met; the `herdr-mod` topic is a merge follow-up; the T020 table is out of date (N1).
- FR-012 met, with the recorded T021 deviation; offline suites are isolated only while the caller's environment is clean (S1).
- FR-015 met as written: SpecForge runs only `hc ls`/`hc get`; inbox and judge skip app views; `f` refuses; `n`, `w`, `A`, `X` use the TUI wording when only the app is present. The 005 close check does not see app agents (S2).
- US3 scenario 3 partly met (S4).
- SC-001, SC-004, SC-005 met; SC-002 partly met (the "10 of 10" check is left to daily use); SC-003 met by hand (T021) with the S3 caveat; SC-006 pending the maintainer's acceptance.

**Checked and holding:**
- The probe never starts a core: `executable`, then `fs_stat` plus a `uv` pipe connect with a 500 ms timer; timer and pipe closed exactly once; a stale socket file gives ECONNREFUSED and no `hc` runs.
- The socket path rule matches the contract and R5, in order.
- Parsing: `ls` must decode to a table with `terminals`; only terminals with a status are kept; `error` becomes `unknown`; labels string→string and sanitized; a failed `hc get` means no labels; `pane_id` always starts with `app:`.
- Address validation keeps option-like addresses off the command line; argv only, 5 s timeout, no stdin.
- Polling: timer stopped and closed on BufWipeout and `_reset`; the `app_reading` guard; a session check drops late results; two failures drop app agents; rebuild only on change.
- Merging into a shallow copy; Herdr's snapshot is never changed; `S.stale` cleared only by a live TUI base.
- Headers: the TUI line stays and the "Herdr app · N agents (read-only)" line is added; "uncertain" while the TUI is uncertain.
- main.js: checks in the contract's order; `checking()` returns first; every path ends in `closeOverlay`, including thrown errors; `hc run` labels are argv.
- Offline tests cannot reach a real core through the default socket path (S1 is the exception); Q-live-012 refuses unless the socket is under `LIVE_TMP`.

**Blockers:** none.

**Should-fix:**
- **S1 — test isolation depends on the caller's environment.** `tests/reader.lua` opens the dashboard (reader.lua:343), which starts app polling, but does not load `tests/support.lua` or clear `HC_SOCKET`, `HC_SESSION`, `XDG_RUNTIME_DIR`; `offline.sh` does not clear them either. With `HC_SOCKET` (or `HC_SESSION` + `XDG_RUNTIME_DIR`) pointing at a live core, the reader suite probes it and runs the real `hc ls`/`hc get`. Probe P-A: 54 of 54 passed with 8 `hc ls --json` calls. Read-only, but it breaks "tests never reach a real herdr-core" (constitution V, FR-012). Fix: unset `HC_*` and `XDG_RUNTIME_DIR` in `offline.sh` and `reader.lua` (or pin `vim.g.specforge.hc_socket`). Test: a guard that fails on any `hc` call when no fake is configured, or P-A as a check.
- **S2 — `X` ignores app agents in the worktree it removes.** `workspaces.lua:1419` (`blocker`) checks only TUI panes. With the TUI live and a "working · app" agent shown under the feature, `X` plus the typed name removes the worktree under it, and the confirmation does not mention it. Fix: in `M.close_workspace`, refuse when the feature holds an app view that is working or blocked ("agent <name> (pane app:tN) is working in the Herdr app"). Test: H3b — `X` refuses, sends no `workspace.close`, leaves the worktree.
- **S3 — removal leaves parked launchers unreachable.** RECIPE.md:32. A hidden (parked) `nvim -c SpecForge` keeps running with no pane and no key to show it, and keeps polling every 3 s. Fix: in Remove, list terminals labelled `specforge.launcher`, tell the person, and with consent show each (`terminal.keep`) to quit, or end it. Test: the removal walk-through with one launcher parked; afterwards no `specforge.launcher` terminal.
- **S4 — US3 scenario 3 holds only while the TUI is offline.** dashboard.lua:665, inbox.lua:1565. With the TUI live and an app agent blocked, the row and roll-ups show "blocked", the inbox is empty, and nothing says answering app agents isn't supported. Fix: when any app view is blocked, one dim line: "N Herdr-app agent(s) blocked: answer them in the Herdr app; SpecForge cannot answer them yet." Test: extend H3 (TUI live).

**Notes / low:**
- **L1:** the probe honours `vim.g.specforge.hc_socket` but `hc` runs with the unchanged environment (hcore.lua:35, 134–150); if they differ, `hc ls` can start a default core. Fix: pass `HC_SOCKET=<probed path>` to every call; document the setting. Test: H2b.
- **L2:** `stop_app_poll` resets `app_reading` and a stale callback clears it again (dashboard.lua:1120, 1154); a close-and-reopen during a slow read can overlap two reads. Harmless today. Fix: a per-session token.
- **L3:** main.js:39 does not check the Neovim version, though the warning names 0.10. Parse `NVIM vX.Y` or reword.
- **L4:** main.js:34 — if the launcher is shown in another tab of the space, the first press parks it there and seems to do nothing.
- **L5:** the recipe notice (RECIPE.md:11) does not say SpecForge in the pane reads herdr-core's agent list every 3 s and the registered repositories.
- **N1:** verification.md's T020 table still says preview.png is Pending.
- **N2:** the mod's checks and the pane run the user's full Neovim config; a plugin manager may use the network or exceed the 15 s timeout, which then reads "SpecForge is not installed". Worth a Watch out line.
- **N3:** a hidden SpecForge keeps polling (one probe plus 1+N `hc` every 3 s). Fine at current scale.
- **N4:** a quick double or triple press might start two launchers in a space while the first open's checks run. Not reproduced.
- **N5:** Q-live-012 does not check "focus or close refuses"; covered offline by H3.
- **N6:** `:SpecForge` from any unregistered folder now shows the notice line, also outside the app. Intended (T008).

**Verdict:** no blockers. Accept for Review 2, preferably after S1–S4 are fixed with their tests.

**Fixes after Review 1** (2026-12-11, at the maintainer's go-ahead: S1–S4, L1, L3, L5, N1 and N2 fixed, plus the dogfooding note on the `f` wording; L2 fixed too, because it showed up in the tests; L4, N3–N6 accepted as recorded, L4 and N3 also named in the recipe's Watch out):
- **S1:** `tests/offline.sh` unsets every `HC_*` and `XDG_RUNTIME_DIR`, and puts a tripwire `hc` first on PATH that logs and exits 97; the run fails if it was called. `tests/reader.lua` clears `HC_SOCKET`, `HC_SESSION` and `XDG_RUNTIME_DIR` itself, as support.lua and observer.lua do.
- **S2:** `workspaces.close` takes an optional `other_busy()`, checked with the other blockers before and after the prompt. The dashboard passes one that names a working or blocked app agent placed under the feature: "agent <name> (pane app:tN) is <state> in the Herdr app". H3 (TUI live, the main checkout's workspace tagged 004-b, a blocked app agent under it) asserts the refusal and that no `workspace.report_metadata`, `worktree.remove` or `workspace.close` is sent.
- **S3:** RECIPE.md's Remove first lists terminals labelled `specforge.launcher` and, with the person's go-ahead, shows (`terminal.keep`) or ends (`hc kill`) each; Done when names it; the contract says the same. Not run live (no app in the review loop); the next removal walk-through checks it.
- **S4:** while any app agent is blocked, the dashboard header says "N Herdr-app agent(s) blocked: answer in the Herdr app; SpecForge cannot answer it/them yet", with the TUI live or not. H3 asserts it with the TUI live.
- **L1:** every `hc` call gets `HC_SOCKET=<probed path>`; the fake `hc` logs it and H1 asserts it equals the probed socket. Contract app-agents.md updated.
- **L3:** the warning now reads "Neovim was not found; SpecForge needs 0.10 or newer" (main.js, RECIPE.md, contract).
- **L5:** the recipe's notice adds that SpecForge in the pane reads the registered repositories and, every 3 s, the app's agent list, and that the checks run the person's own Neovim configuration.
- **N1:** the T020 row above marks `preview.png` as passed.
- **N2:** RECIPE.md Watch out names the plugin-manager network and the 15 s check timeout.
- **L2:** each app read carries its own token; stopping the poll drops it, and `hcore.read` takes an `alive()` check before each further `hc` call, so a read in flight from a closed dashboard runs no more `hc` and its result is ignored. Found while fixing: a late `hc get` from H1 landed in H2's fake core log (H2 failed once).
- **P6:** the comparison ignores observation times, which could tick over between the two opens (failed once).
- **`f` wording:** "Herdr-app agent: focus needs the Herdr TUI" (short enough for a narrow pane); H3 updated.
- Runs: `tests/offline.sh` twice, deny profile and the new `hc` tripwire active: observer 29, reader 54, agents 26, workspaces 20, inbox 11, waiting 13 passed both times. `herdr-app check herdr-app/mods/specforge` passes (isolated app home).

## Independent Review 2

Confirmation review of `df9b0d0..a9bfe3b` by an independent agent (2026-12-12), the second and last review for this slice (Constitution VI). No edits by the reviewer; working tree left clean.

- **Review 1 items:** S1, S2, S4, L1, L2, L3, L5, N1, N2, P6 and the `f` wording are fixed and none regressed. S3 is fixed in the docs and is still to be checked live on the next removal. L4 and N3–N6 are accepted and recorded.
- **New findings (low, docs only):**
  - **N-1:** `contracts/app-agents.md` still had the old refusal text.
  - **N-2:** the contract said both "`HC_SOCKET` given" and "environment unchanged".
  - **N-3:** the contract did not describe the S2 close refusal or the S4 header line.

  All three are fixed in the contract. research.md and tasks.md keep the old wording as history.
- **Runs:** `tests/offline.sh` under `env -i`: observer 29, reader 54, agents 26, workspaces 20, inbox 11, waiting 13 (153/153), exit 0. The tripwire did not fire. `node --check main.js` exits 0. No live checks.
- **Verdict:** ready to merge with notes. Next: maintainer acceptance, then merge to main.

## Maintainer acceptance

Accepted by the maintainer on 2026-12-12, after Review 1 (`a9bfe3b` fixes) and Review 2 (`c7f8678`, ready to merge with notes). Still to be checked in daily use:
- the "Remove" steps (S3), on the next uninstall;
- ten opens with the key landing on SpecForge.

Next: merge to main. The `herdr-mod` topic is added at publication.

## Add, upgrade and remove walk-through (after acceptance)

**Date:** 2026-12-14, on main at `cc2ed5b`. The maintainer drove the app's own agent (Claude Code) in an isolated Herdr app:
- fresh `HERDR_APP_HOME`, `HC_SESSION=sfremove` and scratch `XDG_*`;
- the app's own default `keys.json`, plus one test binding `cmd-shift-y` standing in for the person's own key.

The home was copied before the add and compared after each step. This closes the FR-003 and S3 gaps recorded in Review 1 and Review 2.

- **Setup note:** a hand-written `keys.json` replaces all of the app's default keys (cmd-v paste included). The first try was restarted without one, so the app wrote its defaults.
- **Add:** the agent stopped first and waited for the go-ahead. It added only `mods/specforge/` and `cmd-shift-s → mod.open:specforge`; the app made `data/specforge/`. `herdr-app check` passes, and cmd-shift-s opens SpecForge (terminal labelled `specforge.launcher`). **Pass.**
- **Upgrade** from the same files: nothing replaced, `cmd-shift-s` not added twice, check passes. **Pass**, but this only shows the upgrade is safe to repeat; an upgrade to changed files was not run.
- **Remove**, with the launcher hidden (parked: no pane, still running, label kept):
  - the agent listed the herdr-core terminals and found only the SpecForge terminal;
  - it asked whether to show it (`terminal.keep`) or end it, and the maintainer chose show;
  - it deleted `mods/specforge/`, `data/specforge/` and the key;
  - the maintainer quit Neovim with `:q`.

  Afterwards:
  - `keys.json` matches the original as JSON (only the spacing changed), with `cmd-shift-y` kept and no `keys.error`;
  - no `specforge.launcher` terminal is left;
  - every other difference is a file the app rewrites (`view.json`, `seen.json`, `shared.json`, the sheet mods' stores).

  **Pass** (FR-003, SC-003, S3).
- **Cleanup:** the scratch app, its terminals and the `sfremove` core were stopped.
- **Note:** the maintainer's real app window had exited at 08:40, just before the scratch app was restarted. The walk-through only stopped its own app by pid and its own core. The real core kept running.

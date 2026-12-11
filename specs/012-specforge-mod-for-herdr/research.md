# Research: SpecForge Mod for the Herdr App

**Feature** 012-specforge-mod-for-herdr · **Date** 2026-12-10

Sources read on 2026-12-10:

- the Herdr app's agent guide, `defaults/AGENTS.md`, and its type file `defaults/herdr.d.ts`, in `herdrdev/herdr-app` at commit 68723d07ab (version 0.1.21, 2026-12-08);
- herdr-core's `docs/commands.md` in `herdrdev/herdr-core` at commit 659a754703;
- herdr-nvim's `herdr-app/` folder (`ChmaraX/herdr-nvim`, main);
- SpecForge's own 2026-11-29 Herdr research (`docs/research/2026-11-29-herdr.md`).

With the maintainer's consent, the Herdr app 0.1.21 (Homebrew cask) and herdr-core `hc` 0.1.23 (the official installer, checksummed and code-signed, into `~/.local/bin`) were installed on 2026-12-10. herdr-core was checked live on an isolated core (`HC_SESSION=sf012t` and scratch `XDG_*`, the test isolation `hc --skill` prescribes); the findings are marked **(live, 2026-12-10)**. The app's commands were checked with `herdr-app commands`, which needs no window. What still needs a running app window is marked **(live check)** and is confirmed by task T001, with the maintainer, before the mod's code depends on it.

## R1 — How a mod gets listed in the gallery

**Decision.** Follow the app guide's sharing rule, which herdr-nvim also follows:

- a public GitHub repository with a folder laid out like the app's configuration folder (`mods/<name>/`, plus a `keys.json` with the keys the mod expects);
- a `RECIPE.md` (the brief another agent could build the mod from) and a `preview.png` (a screenshot);
- the repository topic `herdr-mod`.

The guide says the mod "shows up at herdr.dev/layouts or herdr.dev/mods within the hour". The `RECIPE.md` order is fixed by the guide: name and paragraph with the preview, then **What you see**, **How it behaves**, **Built from**, **Watch out** and **Done when**.

**Rationale.** The rule is the app's own (AGENTS.md, "Layouts and mods other people made"), not a guess. It confirms the `herdr-mod` topic noted in the 011 release plan. Adding the topic is a publication step, so it goes on 011's publication checklist (spec US4).

**Alternatives.** None. The gallery page itself has no submission form.

## R2 — How the app's agent adds a mod, and whether SpecForge needs an installer

**Decision.** There is no installer script. The app's agent follows its own five steps:

1. read the recipe and every file;
2. copy `mods/specforge/` into `mods/` without overwriting, renaming the mod if the name is taken;
3. fit the mod to this setup only where its assumptions fail;
4. merge `keys.json`, asking before replacing a key the person already uses;
5. run `herdr-app check`.

`RECIPE.md` adds only what this mod needs: the prerequisite checks (R6), the "it runs programs" notice, the upgrade (replace the folder) and the removal (delete the folder and the one key whose action is `mod.open:specforge`).

**Rationale.** herdr-nvim needs an installer because it downloads a binary and edits the layout. SpecForge's mod is two small files with no binary and no layout change, so the guide's standard path covers install, upgrade and removal. This satisfies FR-002 to FR-005 with the smallest design (Constitution VIII).

**Spec correction.** FR-003's "uninstall option" is the recipe's removal section. The Key Entities "install record" is dropped. The mod's only footprint outside its folder is its key, which is found by its action, and the launcher terminals, which are found by their label (R3).

**Alternatives.** An installer script, as herdr-nvim has. Rejected: it adds code with nothing to install.

## R3 — The launcher: opening and closing a pane that runs SpecForge

**Decision.** The mod has no visible panel. It copies herdr-nvim's pattern: the key runs `mod.open:specforge`, which opens the mod as an invisible 1×1 popup (`mod.json`: `"place": "none"`, `"overlay": {"kind": "popup", "width": 1, "height": 1, "frame": "none"}`). The mod's code toggles, then closes its overlay:

- **No launcher terminal in this space:** `hc run --bg --json --no-parent --cwd <focused folder> --label herdr.space=<space> --label herdr.tab=<tab> --label specforge.launcher=<space> -- nvim -c SpecForge`. The app shows a terminal with `herdr.space` and `herdr.tab` labels at once, as a split on the right of that tab. (Planned first as `pane.split` plus `hc label`; T001 found that `pane.split` returns nothing and its focus change drops the popup.)
- **Launcher shown in this space:** `terminal.park {terminal}` puts it away. It keeps running, with Neovim's buffers and cursor intact.
- **Launcher parked:** `terminal.keep {terminal, place: "right"}` shows it again.

The launcher is found through `terminals()`, by the `specforge.launcher` label that matches the shown space. Switching space finds that space's own launcher, which satisfies US2 scenario 4. The command palette also lists "SpecForge" (`mod.json` `palette`), which is the button of FR-007.

**(live, 2026-12-10)** `herdr-app commands` lists `pane.split {direction, pane?, argv?, mod?, props?}`, `terminal.keep {terminal, place?}` ("give a running terminal without a pane a pane: a new tab, or right/down"), `terminal.park {terminal}` ("take a terminal's pane away …; it keeps running") and `mod.open {name}` ("toggle a mod as the overlay its mod.json describes").

**(live, 2026-12-11, T001)** Confirmed in an isolated app window ([verification](verification.md#t001-live-check)); these were the open items:

- the new terminal's address: from `hc run --json`, since `run("pane.split")` returns `null`;
- the folder: passed as `--cwd focused().cwd`;
- park and keep keep the same `pid`; parked, the app's `herdr.space` label is removed, which is how the mod tells shown from parked;
- an overlay mod may run these commands from `init` and then close itself, provided the `run` is its last action;
- `terminals()` shows the label.

**Rationale.** The app's terminals keep running when parked, which gives "the same Neovim session comes back" (US2 scenario 5) for free. herdr-nvim proves the overlay-toggle pattern works in the app.

**Alternatives.**
- Close and restart Neovim each time: this loses the session (US2 scenario 5). Rejected.
- A visible mod panel that embeds a terminal block: this is more code and adds a second header. Rejected.

## R4 — Pointing the dashboard at the space's repository

**Decision.** The launcher runs `nvim -c SpecForge` in the space's folder. SpecForge's dashboard lists every registered project. A small change (FR-007, US2 scenarios 1 and 2) makes the cursor start on the project that contains Neovim's working folder, or on its worktree row (010). If the folder is in no registered project, the header shows one line saying so, and how to register it. Nothing else changes.

**Rationale.** The dashboard is already the whole product. A per-repository filter would be a new view.

**Alternatives.**
- A new `:SpecForge <path>` argument. Rejected: the working folder already carries the path.

## R5 — Reading Herdr-app agents (FR-014, FR-015)

**Decision.** A new module, `lua/specforge/hcore.lua`, reads herdr-core with `hc ls --json`. This is a read-only, published CLI; AGENTS.md says `terminals()` mirrors it. The module turns each terminal that reports an agent status into a pane-shaped record, so that 004's placement (`agents.build`) is reused unchanged:

- `pane_id = "app:" .. address`;
- `agent` = the reported app;
- `agent_status` = status;
- `cwd`;
- `tokens` = labels, so a `specforge_feature` label still wins.

These records are merged into the snapshot before `agents.build`. Every resulting view carries `origin = "app"`.

- **Polling.** Every 3 s while the dashboard is open, with a 5 s timeout. There is no stream: `hc events` would need a second long-lived process for a read-only view.
- **No `hc` on PATH, or no running core:** no read and no message. The dashboard behaves exactly as today (US3 scenario 6).
- **Herdr TUI offline but herdr-core up:** app agents still show. The TUI-only actions refuse (R7).

**(live, 2026-12-10)** Findings on hc 0.1.23:

- `hc ls --json` returns `{"terminals": [{address, agent, cwd, name, state, status, turn}]}`. `status` is a plain word, present only while the program reports one; `agent` is the reporting app (for example `claude-code`); `cwd` is the working folder. **Labels are not included.**
- `hc get <t> --json` includes `labels` (and `status: {app, state}`). So SpecForge calls `hc get` once per terminal that has a status, to read the `specforge_feature` label. One call takes about 5 ms.
- Status words, from herdr-core's `status.rs`: `working`, `blocked`, `idle`, `done`, `error` (and `clear`, which removes the status). `error` maps to `unknown`.
- **Every `hc` call starts a stopped core** on macOS, even `hc server status` (it reported an uptime of 11 ms). So SpecForge must not run `hc` unless a core is already running. Before each poll it opens a connection to the core's socket, which starts nothing, and closes it again. Only if that succeeds does it run `hc`. The socket path follows herdr-core's rule (`paths.rs`, `platform/unix.rs`): `$HC_SOCKET`; else `$XDG_RUNTIME_DIR/herdr-core/<session>.sock`; else `<$XDG_STATE_HOME or ~/.local/state>/herdr-core/<session>/<session>.sock`. `<session>` is `$HC_SESSION` or `default`. A `socket` set in herdr-core's `config.toml` is not followed; the setting `vim.g.specforge.hc_socket` overrides the path. `hc server stop` removes the socket.
- The status report a test program prints is `ESC ] 7501 ; state=<word>:app=<name> ESC \`. A fake agent printing `working`, then `blocked`, showed both states in `hc ls`.

**Rationale.** The 2026-11-29 research found the two products share no agents, so a second read source is required. Reusing the pane-shaped record keeps 004's feature-mapping rule and 010's roll-up counts identical for both sources (FR-014).

**Alternatives.**
- Have the mod write `agents()` to a file for SpecForge to read. Rejected: SpecForge would then depend on the app window being open, and the mod would hold data.
- `hc connect` (the JSON API over stdin and stdout). Rejected: more protocol work than one CLI call, for a read-only view.

## R6 — Prerequisites (FR-006)

**Decision.** The recipe tells the app's agent to check these before copying anything:

- `herdr-app --version` is at least 0.1.21 (the version this was built against; lowered only if checked);
- `nvim --version` is at least 0.10;
- `nvim --headless -c "if exists(':SpecForge') != 2 | cquit | endif" -c q` succeeds, which shows SpecForge's command exists in that Neovim. (A `lua require('specforge')` check does not work: Neovim exits 0 on that error, and lazy-loaded plugins are not on the path until used. T001.)

If any check fails, the agent stops and names it. At run time, the mod checks `nvim --version` and, once per app session, that the `:SpecForge` command exists (`nvim --headless -c "if exists(':SpecForge') != 2 | cquit | endif" -c q`). If either fails, the mod posts a notification naming what is missing instead of opening a pane that exits or shows an "E492: Not an editor command" error.

## R7 — Keeping app agents read-only (FR-015)

**Decision.** There is one guard, `agents.is_app(view)`:

- `dashboard._feed_inbox` skips app views, so app agents are never in the inbox or seen by the judge;
- every dashboard action that targets an agent or its workspace (focus, close, answer, start with agent) checks the guard first. On an app view it stops before any request with "This agent runs in the Herdr app; <action> needs the Herdr TUI".

On an app agent's row, the dashboard shows its origin as `app` (US3 scenario 5).

## R8 — The key

**Decision.** `cmd-shift-s` in the `global` section. It is unbound in the app's shipped `keys.macos.json` (0.1.21). The guide's merge step keeps any binding the developer already has (FR-004). macOS only, as the spec assumes.

## R9 — Tests

**Decision.** Lean, as the maintainer prefers:

- **Offline (agents suite).** H1–H4 use a fake `hc` script on PATH that prints fixture JSON:
  - H1: placement and roll-up of app agents;
  - H2: no `hc`, so the dashboard is unchanged;
  - H3: the inbox excludes app agents, and every agent action refuses on them;
  - H4: TUI and app agents together, each marked with its source.

  The process guard in the 001 suite exempts `hc ls` and `hc server status`, as it exempts read-only Git.
- **Live, Q-live-012.** Real `hc` under its own `HC_SESSION` and scratch `XDG_*`. One terminal reports a status through OSC 7501 (`ESC]7501;state=working:app=fake-agent ESC\`, as checked on 2026-12-10) and is labelled for a scratch feature. SpecForge must show it under that feature and update its state. A second check: with no core running, a dashboard poll must start none (the socket probe).
- **The mod.** `herdr-app check herdr-app/mods/specforge`, then the recipe walk-through and dogfooding by the maintainer in the real app (SC-001, SC-002 and SC-006). There are no JavaScript unit tests: the mod is about 80 lines of glue, and the app's check plus dogfooding cover it.

## R10 — Numbering and VISION

Slice 011 (the release, on its own branch) renumbers Evidence Hooks to 012 in VISION.md. This slice adds "012: SpecForge mod for the Herdr app" and moves Evidence Hooks to 013 (FR-013). When both branches merge, VISION.md will conflict. The resolution is: 011 release, 012 this mod, 013 Evidence Hooks.

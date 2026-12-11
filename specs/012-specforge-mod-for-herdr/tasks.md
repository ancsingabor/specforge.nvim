---
description: "Tasks for 012 SpecForge Mod for the Herdr App"
---

# Tasks: SpecForge Mod for the Herdr App

**Input**: [spec](spec.md), [plan](plan.md), [research](research.md), [data model](data-model.md), [mod contract](contracts/mod-launcher.md), [app agents contract](contracts/app-agents.md), [validation guide](quickstart.md)

**Tests**: the lean checks from research R9:
- H1–H4 in the existing `tests/agents.lua`, with a fake `hc`;
- one live case, Q-live-012, in `tests/herdr_live.lua`;
- `herdr-app check` for the mod;
- the recipe walk-through and dogfooding.

There are no JavaScript unit tests and no new suite.

**Format**: `- [ ] T### [P?] [US?] description with file path`. `[P]` marks a task that changes a different file and has no unfinished dependency.

**Isolation (FR-012)**: never touch the maintainer's own Herdr app, core or TUI session.
- `hc`: its own `HC_SESSION` and scratch `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `XDG_DATA_HOME` and `XDG_RUNTIME_DIR`.
- The app: its own `HERDR_APP_HOME`.
- Stop only the test cores you started.

Story mapping (spec):
- **US1** Add SpecForge to the Herdr app from one line (P1)
- **US2** Use SpecForge inside the Herdr app (P1)
- **US3** Herdr-app agents appear in SpecForge, read-only (P2)
- **US4** Listed in the gallery (P2)

## Phase 1: Setup

- [X] T001 With the maintainer present (a window opens), start the Herdr app with an isolated `HERDR_APP_HOME` and `hc` with its own `HC_SESSION` and scratch `XDG_*`. Confirm the remaining **(live check)** items of research R3 with a throwaway mod in that home, and record each answer in a new `specs/012-specforge-mod-for-herdr/verification.md` under "T001 live check":
  - how the mod gets the new terminal's address after `run("pane.split", {direction: "right", argv: [...]})` (the return value, or `focused().terminal` after it);
  - that the new terminal starts in the focused pane's folder;
  - that `terminal.park` followed by `terminal.keep {place: "right"}` keeps the same process (same `pid` in `hc get <t> --json`);
  - that a mod opened with `mod.open` as an invisible popup can run these commands from `init` and then `closeOverlay`;
  - that a label set with `hc(["label", t, "specforge.launcher=<space>"])` shows in `terminals()[i].labels`.

  **Gate:** if any item fails, update [research](research.md) R3 and the [mod contract](contracts/mod-launcher.md) with the maintainer before T006. Stop the test core when done.
- [X] T002 [P] Update `VISION.md` (FR-013, research R10):
  - add the delivery entry `012: SpecForge Mod for the Herdr App`, with one sentence: "a Herdr-app mod (gallery topic `herdr-mod`) that opens SpecForge's Neovim dashboard in a pane, per space; Herdr-app agents show in the dashboard read-only";
  - renumber "Evidence Hooks & Completion Gate" to `013`;
  - in Open design questions, note that herdr-core (`hc`) is now read for agents.

  If 011's entry is not on this branch, leave a placeholder line `011: Open-Source Release (on branch 011)`, so the 011 merge resolves to: 011 release, 012 mod, 013 Evidence Hooks.

## Phase 2: Foundational

None. T001 gates the mod's code (US1 and US2). US3 does not depend on it: herdr-core was checked at planning.

## Phase 3: User Story 1 — Add SpecForge to the Herdr app from one line (P1) 🎯 MVP

**Goal:** the app's agent can add, upgrade and remove the mod from `herdr-app/RECIPE.md` alone, and the mod passes the app's check.

**Independent test:** [validation guide §4–5](quickstart.md). `herdr-app check herdr-app/mods/specforge` exits 0. In an isolated app, the agent given "Read ~/.config/herdr-app/AGENTS.md, then add this mod: <path to herdr-app/>":
- says what the mod runs and reads before it changes anything;
- checks the prerequisites;
- adds the mod and binds `cmd-shift-s`, or keeps an existing binding and says so.

Removal restores the configuration folder.

- [X] T003 [P] [US1] Create `herdr-app/mods/specforge/mod.json`:

  ```json
  { "place": "none", "title": "SpecForge", "overlay": { "kind": "popup", "at": "top", "width": 1, "height": 1, "frame": "none" }, "palette": [ { "title": "SpecForge", "command": "mod.open", "args": { "name": "specforge" }, "words": "spec kit dashboard neovim" } ] }
  ```

  The palette entry is the "button" of FR-007 (spec correction from planning).
- [X] T004 [P] [US1] Create `herdr-app/keys.json` as `{ "global": { "cmd-shift-s": "mod.open:specforge" } }`. Use the app's own section format, not herdr-nvim's per-OS installer format. `cmd-shift-s` is unbound in the app's shipped 0.1.21 macOS keys (research R8).
- [X] T005 [US1] Write `herdr-app/RECIPE.md`. Follow the app guide's order ([mod contract, Recipe obligations](contracts/mod-launcher.md#recipe-obligations-herdr-apprecipemd)):
  - `# SpecForge`, one paragraph, then `![SpecForge](preview.png)`;
  - **Adding it (for the app's agent)**. First tell the person that it runs `nvim` and `hc run`, reads nothing outside Neovim's own SpecForge setup and uses no network (FR-002, FR-010). Say that Herdr-app agents show in SpecForge read-only, and that the inbox, answering, the judge and feature workspaces need the Herdr TUI (FR-016). Then the prerequisite checks of research R6, stopping and naming any that fail (FR-006). Then the guide's steps 2–5: copy `mods/specforge/` without overwriting; merge `keys.json`, asking before replacing a key; run `herdr-app check`;
  - **Upgrade:** replace `mods/specforge/`;
  - **Remove:** delete `mods/specforge/` and the `global` key whose action is `mod.open:specforge`. Running SpecForge panes are left alone; `:q` ends them (FR-003);
  - **What you see**, **How it behaves**, **Built from**, **Watch out** and **Done when**. Fill these after T006–T008, from the real files (US2).
- [X] T006 [US1] Create `herdr-app/mods/specforge/main.js` as a gpui-kit `View`. Its `init` returns at once when `checking()` is true, and otherwise runs the toggle (T007) and calls `closeOverlay(props().overlay)`. Its render is an empty `div()`. Run `herdr-app check herdr-app/mods/specforge` and fix until it exits 0 (FR-005).

## Phase 4: User Story 2 — Use SpecForge inside the Herdr app (P1)

**Goal:** `cmd-shift-s` (or the palette) opens SpecForge's own Neovim dashboard in a pane for the current space. Pressing it again parks the pane, and pressing it once more brings back the same session.

**Independent test:** in the isolated app with the mod added and a registered Spec Kit repository open in a space:
- the key opens the dashboard with the cursor on that project;
- pressed again, the pane is gone and the other panes are as before;
- pressed again, the same Neovim returns, with the same `pid` and buffers;
- in a space on an unregistered folder, the dashboard shows the one-line notice;
- in a second space, the key opens a second SpecForge pane for that space's repository, and switching back finds the first pane unchanged (US2 scenario 4).

- [X] T007 [US2] In `herdr-app/mods/specforge/main.js`, implement the toggle exactly as the [mod contract, Toggle](contracts/mod-launcher.md#toggle) table says, using what T001 recorded for the new terminal's address:
  - when `nvim` is missing (`exec("nvim", ["--version"])` fails), `notify` "Neovim 0.10 or newer is needed" and nothing else (R6);
  - when SpecForge is not available in that Neovim (`exec("nvim", ["--headless", "-c", "if exists(':SpecForge') != 2 | cquit | endif", "-c", "q"])` exits nonzero; check once per app session and cache a success in the module), `notify` "SpecForge is not installed in Neovim; see RECIPE.md" and nothing else (spec edge case, FR-006);
  - when the space is remote, `notify` and nothing else;
  - when there is no launcher: `hc(["run", "--bg", "--json", "--no-parent", "--cwd", f.cwd, "--label", "herdr.space=" + space, "--label", "herdr.tab=" + f.tab, "--label", "specforge.launcher=" + space, "--", "nvim", "-c", "SpecForge"])` (T001: `pane.split` returns nothing and drops the popup);
  - when the launcher is shown (its labels have `herdr.space`): `terminal.park`;
  - when the launcher is parked: `terminal.keep {place: "right"}`.

  The order of the checks is the contract's: park and keep need no program check.

  Find the launcher with `terminals()` by its `specforge.launcher` label, matched to `focused().space`. Use no `fetch`, no file access, and no program other than the two `nvim` checks and `hc run`. Re-run `herdr-app check`.
- [X] T008 [P] [US2] In `lua/specforge/dashboard.lua` `M.open`, after the first render, place the cursor (research R4):
  - find the registered checkout that contains Neovim's working folder (`vim.fn.getcwd()`). Use 010's grouping, and prefer the worktree row when the folder is inside a linked worktree;
  - when no registered project contains it, add one header line: "This folder is not a registered Spec Kit project: press a to register it" (US2 scenario 2).

  Change nothing else, so that `:SpecForge` from anywhere keeps today's behaviour apart from the cursor.
- [X] T009 [P] [US2] Add test P6 to `tests/workspaces.lua`. Open the dashboard with the working folder inside a registered worktree of a scratch repository, and check that the cursor lands on that worktree row. Open it from an unregistered folder, and check that the notice line is present and no other row changed.
- [X] T010 [US2] Fill the **What you see**, **How it behaves**, **Built from**, **Watch out** and **Done when** sections of `herdr-app/RECIPE.md` from the real `main.js`, `mod.json` and `keys.json`. Include the per-space launcher and its label, the park/keep behaviour, the notifications, and the sizes the app chooses. Done when = the §4–6 checks of the [validation guide](quickstart.md).

## Phase 5: User Story 3 — Herdr-app agents appear in SpecForge, read-only (P2)

**Goal:** agents that run in herdr-core appear under their features in the dashboard, with their live state, marked `app`. They never enter the inbox or the judge, and every agent action on them refuses before any request is sent.

**Independent test:** `tests/offline.sh` (H1–H4) and Q-live-012 ([validation guide §2–3](quickstart.md)).

- [X] T011 [P] [US3] Create `tests/fixtures/fake_hc.sh`, a POSIX `sh` script that stands in for `hc`:
  - `ls --json` prints the file `$FAKE_HC_DIR/ls.json`;
  - `get <t> --json` prints `$FAKE_HC_DIR/get-<t>.json`, or exits 3 when that file is missing;
  - every call appends its arguments as one line to `$FAKE_HC_DIR/calls.log`;
  - any other subcommand exits 2.
- [X] T012 [US3] Create `lua/specforge/hcore.lua` ([app agents contract](contracts/app-agents.md), [data model](data-model.md#app-agent-record-in-memory-hcorelua)):
  - `M.socket_path()` follows research R5's rule in this order: `vim.g.specforge.hc_socket`; `$HC_SOCKET`; `$XDG_RUNTIME_DIR/herdr-core/<s>.sock`; `<$XDG_STATE_HOME or ~/.local/state>/herdr-core/<s>/<s>.sock`, where `<s>` = `$HC_SESSION` or `default`.
  - `M.probe(cb)` tries a `vim.uv.new_pipe()` connection to that path with a 500 ms timeout, closes it at once, and calls `cb(true|false)`.
  - `M.read(cb)` checks, in order: `vim.fn.executable(vim.g.specforge.hc_cmd or 'hc') == 1`, then the probe, then `hc ls --json`, then `hc get <address> --json` for each terminal that has a `status`. Each call uses `vim.system` with a 5000 ms timeout and no stdin. It calls `cb(panes, agents)`, or `cb(nil)` on any failure. **It runs no `hc` at all when the probe fails**, because any `hc` call starts a stopped core.
  - `M.records(ls_json, gets)` is pure. For each terminal with an address and a `status`, it builds the pane-shaped record exactly as the data model table says: `pane_id = "app:" .. address`; `agent` = the sanitized `agent`; `agent_status` = `working`, `blocked`, `idle` or `done`, and anything else (`error`) becomes `unknown`; `cwd`; `tokens = labels`, or `{}` when `hc get` failed; `origin = "app"`. It also returns a matching `agents[]` entry `{pane_id = ...}`. A record without an address or a status is dropped, and all strings pass `agents.sanitize`.
- [X] T013 [US3] In `lua/specforge/agents.lua`:
  - `M.views` copies `p.origin` onto each view as `v.origin`, defaulting to `"tui"` (`v.source` is already 004's placement source);
  - add `M.is_app(v)`, which returns `v.origin == "app"`.
- [X] T014 [US3] In `lua/specforge/dashboard.lua`, poll and merge app agents ([app agents contract, Read and Merge](contracts/app-agents.md#read)):
  - on open, and every 3000 ms while the dashboard is open (a `vim.uv` timer, stopped in `M.close` and on `BufWipeout`), call `hcore.read`. Keep the last good result as `S.app`. After two consecutive failures, set `S.app = nil`. Re-run `rebuild_agents()` when `S.app` changes;
  - in `rebuild_agents`, build the snapshot from `S.herdr.snapshot` when the TUI is live, or else from `{ panes = {}, agents = {}, workspaces = {} }`. Append `S.app`'s panes and agents to a shallow copy, never to Herdr's own snapshot. Run `agents.build` when either source has data;
  - do not poll from `lua/specforge/watch.lua`, because the inbox does not use app agents.
- [X] T015 [US3] In `lua/specforge/dashboard.lua`, keep app agents read-only and visible (FR-015, research R7):
  - `M._feed_inbox` skips every view for which `agents.is_app(v)` is true;
  - on an agent row whose view `agents.is_app`, `M.focus_selected` (`f`) refuses before any request with the message "This agent runs in the Herdr app; focusing it needs the Herdr TUI". Also check every other entry point that acts on a selected agent row, and give each the same guard with its own action name;
  - when the TUI is not live and `S.app` holds app agents, every action that needs the TUI (`n`, `w`, `A`, `X`, and answering from the inbox view) refuses before any request with "<action> needs the Herdr TUI; agents in the Herdr app are shown read-only" instead of today's generic Herdr-unavailable text (US3 scenario 4). With no app agents, today's messages stay;
  - the agent row shows ` · app` after the agent name (US3 scenario 5);
  - with the TUI offline, the header keeps today's Herdr line, and app agents and their roll-up counts still show.
- [X] T016 [US3] In `tests/observer.lua` `CHILD_GUARD`, exempt the following, the same way read-only Git from `workspaces.lua` is exempt:
  - `vim.uv.new_pipe` called from `/lua/specforge/hcore.lua` (the socket probe);
  - `vim.system` whose first argument is the `hc` command, called from `/lua/specforge/hcore.lua`, only for `ls` and `get`.

  Any other `hc` call still fails the session.
- [X] T017 [US3] Add tests H1–H4 to `tests/agents.lua`. Use `fake_hc.sh` through `vim.g.specforge.hc_cmd`, and a listening Unix socket created by the test through `vim.g.specforge.hc_socket`:
  - **H1:** two app terminals in a scratch registered repository, one labelled `specforge_feature=<id>` and one placed by branch. Check that each is under its feature with its state, that `error` shows as unknown, and that the roll-up counts include them.
  - **H2:** with no socket listening, `calls.log` stays empty after three poll periods, and the dashboard matches today's output. Also check that with `hc` not executable, nothing runs.
  - **H3:** a blocked app agent is not in `inbox.items()`, and `f` on its row sends no request to the fake Herdr server and shows the refusal message. With the TUI offline and an app agent present, `X` on a feature shows the "needs the Herdr TUI" message and sends nothing.
  - **H4:** a fake TUI agent and an app agent are both listed under their features, and only the app agent shows ` · app`.
- [X] T018 [US3] Add Q-live-012 to `tests/herdr_live.lua`, and wire it into `tests/herdr_live.sh` if that script lists cases. Use the real `hc` with `HC_SESSION=sfq012` and scratch `XDG_*` (including `XDG_RUNTIME_DIR`), and a scratch repository registered for SpecForge with a feature `001-x`.
  - Before anything starts a core, open the dashboard and wait one poll. Check that the session's socket still does not exist (no core was started).
  - Run `hc run --bg --cwd <repo> --label specforge_feature=001-x -- <script>`, where the script prints `ESC]7501;state=working:app=fake-agent ESC\`, sleeps 3 s, prints `state=blocked`, and sleeps.
  - Check that the agent shows under `001-x` as working, then as blocked, marked `app`, and is not in the inbox.
  - At the end, kill the test terminal and run `hc server stop` for that session only.

## Phase 6: User Story 4 — Listed in the gallery (P2)

**Goal:** the repository holds everything the gallery needs, and publication knows the last step.

**Independent test:** the listing checklist in `verification.md` passes item by item.

- [X] T019 [US4] Take `herdr-app/preview.png` with `herdr-app shot` during dogfooding (T022). It shows the SpecForge pane beside an agent in a space on SpecForge's own repository, with no personal paths or secrets in view.
- [X] T020 [US4] In `specs/012-specforge-mod-for-herdr/verification.md`, add the gallery listing checklist (research R1). Mark each item pass or give a reason:
  - the `herdr-app/` folder has `mods/specforge/` and `keys.json`;
  - `RECIPE.md` has the guide's sections in order;
  - `preview.png` is present;
  - `herdr-app check` passes;
  - the publication step "add the GitHub topic `herdr-mod`" is recorded for 011's publication checklist. If `docs/releasing.md` is not on this branch, record it as a merge follow-up: add "topic `herdr-mod`, then check herdr.dev/mods within the hour" to `docs/releasing.md` when 011 and 012 meet.

## Phase 7: Polish & cross-cutting

- [X] T021 Run `tests/offline.sh` and Q-live-012, then walk through §4–5 of the [validation guide](quickstart.md) in an isolated app, also with `cmd-shift-s` pre-bound. Record the results, the tested commit and any deviations in `verification.md` (SC-001, SC-003, SC-004).
- [X] T022 Dogfooding with the maintainer in the real app, on SpecForge's own repository ([validation guide §6](quickstart.md)). Record the verdicts in `verification.md` (SC-002, SC-006):
  - 10 opens with the cursor on SpecForge;
  - close and reopen restore the same session;
  - opening a spec from the dashboard in the pane works (US2 independent test);
  - the notice in an unregistered folder;
  - an app agent on a feature worktree shows live, marked `app`.

## Dependencies

- T001 gates T006–T007 and T010 (the mod's code and the recipe sections that describe it). T002–T005 and all of US3 (T011–T018) can start at once.
- US1: T003 and T004 can run together → T005 (prerequisite and add sections) → T006.
- US2: T007 after T006. T008 and T009 are independent of the mod. T010 after T007.
- US3: T011, T012 and T013 → T014 → T015 → T016 → T017. T018 after T015.
- US4: T019 during T022. T020 after T010.
- Polish: T021 after all story phases. T022 last, with the maintainer.

## Parallel opportunities

- Right away: T002, T003, T004, T011, T012 and T013 (different files).
- After T001: T006 and T007 (the mod) alongside T014–T017 (the Lua side).
- T008 and T009 alongside any other phase.

## Implementation strategy

1. **MVP (US1 + US2):** T001 → T003–T010. The mod installs from its recipe and opens SpecForge's dashboard in the app. This alone is enough for the gallery listing.
2. **US3:** T011–T018 add Herdr-app agents, read-only. They are independent of the mod, so they can land before or after it.
3. **US4 and polish:** T019–T022, then Review 1 and Review 2 (at most two), then the maintainer's decision. Publication happens with 011's checklist, after acceptance.

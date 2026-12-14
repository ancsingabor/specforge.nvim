# Implementation Plan: SpecForge Mod for the Herdr App

**Feature** 012-specforge-mod-for-herdr · **Date** 2026-12-10 · [Specification](spec.md)

## Summary

This slice adds a Herdr-app mod to the repository that opens SpecForge's existing Neovim dashboard in a pane. It also makes the dashboard show agents running in the Herdr app, read-only.

- **Mod (FR-001–FR-008, FR-010, FR-011):** a `herdr-app/` folder laid out as the app's sharing rule asks. It holds `mods/specforge/` (two files), `keys.json` (`cmd-shift-s`), `RECIPE.md` and `preview.png`. The key opens the mod as an invisible popup, which toggles a per-space herdr-core terminal running `nvim -c SpecForge`. The terminal is created with `hc run` and the app's `herdr.space`/`herdr.tab` labels (T001 replaced `pane.split`), put away with `terminal.park` and shown again with `terminal.keep`, so the session survives (R3). There is no installer, because the app's agent adds, upgrades and removes mods from the recipe (R2).
- **Dashboard focus (FR-007, US2):** the dashboard starts with the cursor on the project or worktree that contains Neovim's working folder. When that folder is in no registered project, it shows a one-line notice (R4).
- **App agents (FR-014–FR-016):** a new `hcore.lua` polls `hc ls --json` (plus `hc get` per agent, for labels) while the dashboard is open, and only when the core's socket answers, because any `hc` call starts a stopped core. It turns agents into pane-shaped records, so 004's placement and 010's roll-up apply unchanged. Each view is marked `origin = "app"`. One guard keeps app agents out of the inbox and the judge, and stops every agent action on them before any request (R5, R7).
- **Gallery (FR-011, US4):** the listing needs a public repository, `RECIPE.md`, `preview.png` and the topic `herdr-mod` (R1). This slice prepares the files. The topic and publication are added to 011's publication checklist.

## Technical Context

| Topic | Design |
| --- | --- |
| Languages | Lua in Neovim 0.12.2, as today. The mod is JavaScript for the Herdr app's gpui-kit runtime (`main.js`, about 80 lines); it is the app's mandated mod language, not a new dependency of the core. |
| Herdr app | 0.1.21, installed 2026-12-10 (Homebrew cask). Commands (checked with `herdr-app commands`): `pane.split {argv}`, `terminal.park`, `terminal.keep {place}`, `mod.open`; module `herdr`: `focused`, `terminals`, `spaces`, `exec`, `hc`, `notify`, `closeOverlay`, `checking`. Window behaviour: checked live in T001 (verification.md). |
| herdr-core | `hc` 0.1.23, installed 2026-12-10, checked live on an isolated core: `hc ls --json` (address, agent, cwd, status), `hc get <t> --json` (labels); `hc run` (the mod only). Any `hc` call starts a stopped core, so SpecForge probes the socket first (R5). |
| Herdr TUI | 0.9.5, unchanged. All existing actions, inbox and judge keep using it. |
| Storage | None new. |
| Testing | Offline H1–H4 in `tests/agents.lua` with a fake `hc`; Q-live-012 with real `hc` under an isolated home; `herdr-app check`; recipe walk-through; dogfooding ([validation guide](quickstart.md)). |
| Performance | One `hc ls --json` every 3 s while the dashboard is open (5 s timeout); the toggle itself is two app commands. |
| Platform | macOS only (spec assumption). |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. No artifact is written. | Unchanged: the launcher shows the existing dashboard. |
| II — local-first | Pass | Neovim stays the interface (the mod only hosts it). Agents still run locally; herdr-core is local. Remote spaces are refused. |
| III — deterministic coordination | Pass | App agents are re-read every poll and SpecForge keeps no app-agent state beyond the last poll, as 004 does for the TUI. Placement is unchanged. |
| IV — bounded autonomy | Pass | No new action. App agents are read-only; every action on them refuses before any request (FR-015). The mod's only effects are a pane, park/keep and a label on its own launcher terminal (excepted in FR-015). |
| V — isolation and security | Pass | `hc` output is untrusted and sanitized. The mod runs only `nvim` and `hc run`, uses no network, reads no file. The recipe tells the person this before any change. All checks run under an isolated home; never the maintainer's app, core or TUI. |
| VI — evidence-based completion | Pass | H1–H4, Q-live-012, `herdr-app check`, the recipe walk-through and dogfooding cover every FR and SC. At most two reviews. |
| VII — replaceable integrations | Pass for herdr-core (checked live); **conditional** for the app window's behaviour. | herdr-core checked against hc 0.1.23; app commands checked against 0.1.21. The behaviour that needs a window (R3) is confirmed by T001 before the mod's code (gate). Published interfaces only: app commands, the `hc` CLI, herdr-core's documented socket location. No fork or patch. One new module, `hcore.lua`, justified by FR-014. The mod lives in `herdr-app/`; the core does not depend on it. |
| VIII — incremental delivery | Pass | Smallest design: no installer, no native panel, no new store. Dogfooded on SpecForge in the app. |

No violation. The window-dependent part of VII is met by the T001 gate, because it needs the maintainer and an open app window; this is a planning condition, not an exception (no code relies on an unconfirmed capability).

**Spec corrections made at planning** (to record in spec.md):
- FR-003's "uninstall option" is the recipe's Remove section; the Key Entity "Install record" is dropped (R2).
- FR-007's "button" is the command-palette entry "SpecForge" (R3).

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Mod contract](contracts/mod-launcher.md) · [App agents contract](contracts/app-agents.md) · [Validation guide](quickstart.md)

### Source code (repository root)

```text
herdr-app/                     # new; the gallery package (FR-001, FR-011)
├── RECIPE.md
├── keys.json
├── preview.png                # taken at dogfooding
└── mods/specforge/
    ├── mod.json
    └── main.js
lua/specforge/
├── hcore.lua                  # new: hc ls --json → pane-shaped records (R5)
├── agents.lua                 # + origin field, is_app guard
├── dashboard.lua              # + poll hcore, merge, app marker, cursor on cwd project (R4), refusals (R7)
└── inbox.lua                  # unchanged unless an entry point needs the guard (R7)
tests/
├── agents.lua                 # + H1–H4
├── fixtures/fake_hc.sh        # new: prints fixture JSON
├── observer.lua               # process guard exempts the socket probe and hc ls / hc get
├── workspaces.lua             # + P6 (cursor on the working folder's project, notice)
└── herdr_live.lua / .sh       # + Q-live-012
VISION.md                      # 012 this slice, Evidence Hooks → 013 (FR-013)
```

## Risks

| Risk | Effect | Response |
| --- | --- | --- |
| Any `hc` call starts a stopped core (confirmed) | A side effect on every poll | Socket probe first; no `hc` call without a reachable socket (R5); Q-live-012 checks it |
| herdr-core moves its socket location | App agents silently disappear | `vim.g.specforge.hc_socket` override; the rule is recorded with its source files |
| `terminal.park`/`keep` do not keep the process | No session persistence (US2 scenario 5) | Fall back to `pane.close` hiding via `terminal.keep` alternatives found in T001, or accept a restart and amend the spec with the maintainer |
| App version moves (weekly releases) | Mod check fails later | `Done when` in the recipe; the mod uses only documented commands |
| VISION.md conflict with 011's branch | Merge conflict | R10 resolution order |

## Complexity Tracking

None.

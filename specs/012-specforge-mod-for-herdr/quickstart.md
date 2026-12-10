# Validation Guide: SpecForge Mod for the Herdr App

**Feature** 012-specforge-mod-for-herdr · [Specification](spec.md) · [Mod contract](contracts/mod-launcher.md) · [App agents contract](contracts/app-agents.md)

## Prerequisites

- Herdr app ≥ 0.1.21 and herdr-core (`hc`) ≥ 0.1.23 (both installed on 2026-12-10).
- Neovim ≥ 0.10 with SpecForge on its runtime path.
- Never use the maintainer's real Herdr app, core or TUI session for automated checks: give `hc` its own `HC_SESSION` and scratch `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `XDG_DATA_HOME` and `XDG_RUNTIME_DIR`, and the app its own `HERDR_APP_HOME` (Constitution V, FR-012). Stop only the test core you started.

## 1. Live capability check (T001, before any code)

herdr-core's checks were done at planning (research R5). With the maintainer, in the app under an isolated `HERDR_APP_HOME`, confirm the remaining **(live check)** items in research R3 and record them in `verification.md`:

- how the mod gets the new terminal's address after `pane.split` with `argv`, and that it starts in the focused pane's folder;
- `terminal.park` then `terminal.keep` keep the same Neovim process;
- an overlay mod can run these from `init` and close itself; labels show in `terminals()`.

Expected: all confirmed, or the design is changed before implementation.

## 2. Offline suites

```sh
tests/offline.sh
```

Expected: all suites pass, including the agents suite's H1–H4 (fake `hc`).

## 3. Live app agents (Q-live-012)

```sh
tests/herdr_live.sh   # with the new Q-live-012 case
```

Expected: a scratch terminal labelled for a scratch feature and reporting `working` then `blocked` shows under that feature with each state; it is absent from the inbox; a focus or close on it refuses.

## 4. Mod check

```sh
herdr-app check herdr-app/mods/specforge
```

Expected: exit 0, no warnings other than the documented `exec` warning.

## 5. Recipe walk-through (SC-001, SC-003, SC-004)

In the isolated app: give its agent "Read ~/.config/herdr-app/AGENTS.md, then add this mod: <path to herdr-app/>".

Expected: it states what the mod runs and reads before changing anything; prerequisites checked; mod added; `cmd-shift-s` bound. Repeat with `cmd-shift-s` already bound: the binding stays and the agent says so. Remove: the configuration folder matches its state before the add (apart from files the app rewrites).

## 6. Dogfooding (maintainer, SC-002, SC-006)

In the real app, on SpecForge's own repository:

- `cmd-shift-s` opens SpecForge's dashboard with the cursor on SpecForge (10 tries); again closes it; again restores the same session.
- A space on a non-registered folder: the one-line notice.
- An agent started in the app on a feature worktree shows under that feature with its live state, marked `app`.
- Take `preview.png` (`herdr-app shot`).

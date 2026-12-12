# Data Model: SpecForge Mod for the Herdr App

**Feature** 012-specforge-mod-for-herdr · [Specification](spec.md) · [Research](research.md)

No new store. Everything below lives either in the repository (the mod package) or in memory (the app-agent snapshot).

## Mod package (repository, `herdr-app/`)

| Item | Content | Rule |
| --- | --- | --- |
| `herdr-app/mods/specforge/mod.json` | `place: "none"`, invisible 1×1 popup overlay, `palette` entry "SpecForge" (`mod.open {name: "specforge"}`) | Valid for `herdr-app check` (FR-005) |
| `herdr-app/mods/specforge/main.js` | The toggle ([launcher contract](contracts/mod-launcher.md)) | No network; runs only the `nvim` checks and `hc run … nvim -c SpecForge` (FR-010) |
| `herdr-app/keys.json` | `{"global": {"cmd-shift-s": "mod.open:specforge"}}` | Merged by the app's agent; never replaces a binding (FR-004) |
| `herdr-app/RECIPE.md` | The guide's six sections, plus Prerequisites, Upgrade and Remove | States what it runs and reads; app agents are read-only (FR-002, FR-016) |
| `herdr-app/preview.png` | Screenshot of the SpecForge pane in the app | Made at dogfooding (FR-011) |

The package depends on nothing in `lua/`, and `lua/` depends on nothing in `herdr-app/` (FR-001).

## SpecForge pane (Herdr app, at run time)

A herdr-core terminal running `nvim -c SpecForge`.

- **Identity**: the label `specforge.launcher=<space id>`, set when `hc run` starts it. At most one per space; the mod reuses the first it finds.
- **States**: *absent* → (key) → *shown* → (key) → *parked* → (key) → *shown*. Exiting Neovim (`:q`) ends the terminal and closes its pane → *absent*.
- **Shown or parked**: shown while the app's `herdr.space` label is on it; `terminal.park` removes that label, `terminal.keep` restores it (T001).
- **Folder**: the focused pane's folder (`focused().cwd`) when first created.

## App-agent record (in memory, `hcore.lua`)

Built from one `hc ls --json` terminal that reports a status; shaped like a Herdr TUI pane so `agents.build` places it unchanged.

| Field | From | Note |
| --- | --- | --- |
| `pane_id` | `"app:" .. address` | Never collides with TUI pane ids |
| `agent` | `hc ls` `agent` (the reporting app) | sanitized |
| `agent_status` | `hc ls` `status` | `working`, `blocked`, `idle`, `done`; anything else (`error`) → `unknown` |
| `cwd` | `hc ls` `cwd` | where the terminal's shell started |
| `foreground_cwd` | `hc get <t> --json` `foreground.cwd` | where the agent runs; placement prefers it (dogfooding 2026-12-11: `cd repo && claude` from a shell opened elsewhere) |
| `tokens` | `hc get <t> --json` `labels` | `specforge_feature` label keeps 004's precedence; a failed `hc get` means no labels |
| `origin` | constant `"app"` | carried onto the view; drives FR-015 refusals (named `origin` because views already have a `source`: 004's placement source) |

Validation: a record without an address or status is dropped; all strings pass `agents.sanitize`. Output that does not parse as a JSON array makes the read fail silently for that poll (the last good app records are kept for one more poll, then dropped).

## Agent view (existing, 004) — one new field

`origin`: `"tui"` (default, today's views) or `"app"`. `agents.is_app(v)` is `v.origin == "app"`.

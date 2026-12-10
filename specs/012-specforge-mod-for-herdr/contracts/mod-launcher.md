# Contract: the SpecForge mod (Herdr app)

Built against Herdr app 0.1.21 (`herdr.d.ts`, `AGENTS.md` at herdr-app 68723d07ab). Items marked **(live check)** are confirmed by T001.

## Trigger

- Key: `cmd-shift-s` → `mod.open:specforge` (global section).
- Palette: "SpecForge" → `mod.open {name: "specforge"}`.

Both open the mod as an invisible popup; its `init` performs one toggle and calls `closeOverlay(props().overlay)`. During `herdr-app check` (`checking()` is true) it does nothing.

## Toggle

Let `space = focused().space`, `L = terminals().find(t => t.labels?.["specforge.launcher"] === space)`.

| Situation | Action |
| --- | --- |
| `nvim` not runnable (`exec("nvim", ["--version"])` fails) | `notify({title: "SpecForge", body: "Neovim 0.10 or newer is needed", level: "warning"})`; nothing else |
| SpecForge does not load (`nvim --headless -c "lua require('specforge')" -c q` fails; checked once per app session) | `notify` "SpecForge is not installed in Neovim; see RECIPE.md"; nothing else |
| `L` absent | `run("pane.split", {direction: "right", argv: ["nvim", "-c", "SpecForge"]})`; label the new terminal `specforge.launcher=<space>` with `hc(["label", t, ...])` |
| `L` shown in a pane of this space | `run("terminal.park", {terminal: L.address})` |
| `L` exists, not shown | `run("terminal.keep", {terminal: L.address, place: "right"})` |
| Focused space is remote (`spaces()` entry has a machine) | `notify` "SpecForge supports spaces on this computer only"; nothing else |

**(live check)** `pane.split` returns or exposes the new terminal's address; park/keep preserve the process; label visible in `terminals()`.

## Guarantees

- Runs no program other than the two `nvim` checks, `nvim -c SpecForge` and `hc label`; no `fetch`; reads and writes no file (FR-010).
- Never closes or kills a terminal (Neovim's `:q` is the only way the launcher ends).
- Touches no other mod, layout or key.

## Recipe obligations (`herdr-app/RECIPE.md`)

1. Before any change, tell the person: it runs `nvim` and `hc`, reads nothing outside Neovim's own SpecForge setup, uses no network; Herdr-app agents show in SpecForge read-only, and the inbox, answering, the judge and feature workspaces need the Herdr TUI (FR-002, FR-016).
2. Check prerequisites (research R6); stop and name the missing one.
3. Add: the guide's steps 2–5. Upgrade: replace `mods/specforge/`. Remove: delete `mods/specforge/` and the key whose action is `mod.open:specforge`.
4. Sections in the guide's order: What you see, How it behaves, Built from, Watch out, Done when.

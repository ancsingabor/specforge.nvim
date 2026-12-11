# Contract: the SpecForge mod (Herdr app)

Built against Herdr app 0.1.21 (`herdr.d.ts`, `AGENTS.md` at herdr-app 68723d07ab). Items marked **(live check)** are confirmed by T001.

## Trigger

- Key: `cmd-shift-s` → `mod.open:specforge` (global section).
- Palette: "SpecForge" → `mod.open {name: "specforge"}`.

Both open the mod as an invisible popup; its `init` performs one toggle and calls `closeOverlay(props().overlay)`. During `herdr-app check` (`checking()` is true) it does nothing.

## Toggle

Let `f = focused()`, `space = f.space`, `L = terminals().find(t => t.labels?.["specforge.launcher"] === space)`. Checked in this order (T001, [verification](../verification.md#t001-live-check)):

| Situation | Action |
| --- | --- |
| Focused space is remote (its `spaces()` entry has a `machine`) | `notify` "SpecForge supports spaces on this computer only"; nothing else |
| `L` shown (its labels have `herdr.space`) | `run("terminal.park", {terminal: L.address})` |
| `L` parked (no `herdr.space` label) | `run("terminal.keep", {terminal: L.address, place: "right"})` |
| `nvim` not runnable (`exec("nvim", ["--version"])` rejects or exits nonzero) | `notify({title: "SpecForge", body: "Neovim was not found; SpecForge needs 0.10 or newer" (Review 1 L3: the version is not checked at run time), level: "warning"})`; nothing else |
| SpecForge not available (`nvim --headless -c "if exists(':SpecForge') != 2 \| cquit \| endif" -c q` exits nonzero; a success is cached for the app session) | `notify` "SpecForge is not installed in Neovim; see RECIPE.md"; nothing else |
| `L` absent | `hc(["run", "--bg", "--json", "--no-parent", "--cwd", f.cwd, "--label", "herdr.space=" + space, "--label", "herdr.tab=" + f.tab, "--label", "specforge.launcher=" + space, "--", "nvim", "-c", "SpecForge"])`; the labels make the app show it as a split on the right of the focused tab |

The checks for Neovim and SpecForge run only when a new pane is needed; park and keep need no program. Each toggle ends with at most one `run`, followed by `closeOverlay(props().overlay)`: a command that moves focus drops the popup, so nothing may follow it (T001).

## Guarantees

- Runs no program other than the two `nvim` checks and `hc run … nvim -c SpecForge`; no `fetch`; reads and writes no file (FR-010).
- Never closes or kills a terminal (Neovim's `:q` is the only way the launcher ends; its pane closes with it).
- Touches no other mod, layout or key.

## Recipe obligations (`herdr-app/RECIPE.md`)

1. Before any check or change, stop: tell the person in a message of its own, and wait for their go-ahead (dogfooding 2026-12-11: an agent otherwise folds it into its final summary): it runs `nvim` and `hc run`, reads nothing outside Neovim's own SpecForge setup, uses no network; Herdr-app agents show in SpecForge read-only, and the inbox, answering, the judge and feature workspaces need the Herdr TUI (FR-002, FR-016).
2. Check prerequisites (research R6); stop and name the missing one.
3. Add: the guide's steps 2–5. Upgrade: replace `mods/specforge/`. Remove: first list terminals labelled `specforge.launcher` and, with the person's go-ahead, show (`terminal.keep`) or end each (Review 1 S3); then delete `mods/specforge/`, the empty `data/specforge/` and the key whose action is `mod.open:specforge`.
4. Sections in the guide's order: What you see, How it behaves, Built from, Watch out, Done when.

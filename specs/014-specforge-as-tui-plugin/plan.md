# Implementation Plan: SpecForge as a Herdr TUI Plugin

**Feature** 014-specforge-as-tui-plugin · **Date** 2026-12-15 · [Specification](spec.md)

## Summary

This slice adds a Herdr TUI plugin, `herdr-plugin/`, that opens SpecForge's existing Neovim dashboard in its own tab: one tab per project, in the workspace of the project's main checkout. It is a launcher only. SpecForge's Lua core and the 012 mod (`herdr-app/`) do not change.

- **Manifest (FR-002, FR-003, FR-004):** one action, `specforge.open`, and one tab pane entrypoint, `dashboard`. `min_herdr_version` is 0.9.5 and the platform is macOS. Herdr installs, links, updates and removes the plugin; there is no installer of our own.
- **Action (FR-004, FR-005, FR-009):**
  1. A short `sh` entry checks that Neovim is installed, then runs `nvim --clean -l` on a Lua script.
  2. The script reads `herdr api snapshot` and finds the repository root from Herdr's worktree provenance.
  3. It checks the root against SpecForge's project registry, read-only. For a registered project, it finds the main workspace, or creates it with `workspace create`. For an unregistered repository, it uses the focused workspace and never creates one (FR-009, Constitution V).
  4. It closes a SpecForge tab that a Herdr restart left without its Neovim (R12).
  5. It focuses an existing SpecForge pane with `plugin pane focus`. If there is none, it opens a new tab with `plugin pane open --placement tab` and names the tab `SpecForge` (R2–R4).
  6. It keeps no state, apart from a lock against double presses.
- **Pane (FR-007, FR-008):** `nvim` with the developer's own configuration, in the project root, running `:SpecForge` if it exists and otherwise showing a message. Inside the pane, SpecForge reaches the same Herdr through `HERDR_SOCKET_PATH`. It already leaves its own pane out of the agent view through `HERDR_PANE_ID` (R7).
- **Key (FR-004):** Herdr 0.9.5 ignores key bindings in a plugin manifest (R5). The README gives the `[[keys.command]]` block for `prefix+f`, and the developer adds it to their own config.
- **Docs and listing (FR-012, FR-014, FR-015):** the README gains a "Herdr TUI plugin" section and the choice between plugin and mod. VISION.md gains 014 and renumbers Evidence Hooks to 015. The `herdr-plugin` topic waits for acceptance.

**Spec corrections made at planning** (already applied in spec.md):
- FR-004 and SC-001: the key is documented and bound in the developer's config, not shipped (R5).
- FR-009 and the remote edge case: the TUI has no remote workspace to refuse. Remote sessions are out of scope and unchecked (R9).

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | POSIX `sh` (the action entry, a few lines) and Lua run by `nvim --clean -l` (Neovim 0.10+, the maintainer has 0.12.2). Both are already required by SpecForge, so there is no new dependency. |
| **Primary Dependencies** | Herdr TUI 0.9.5, used only through its CLI via `HERDR_BIN_PATH`: `api snapshot`, `workspace create`, `plugin pane open` and `focus`, `tab rename`, `notification show`. Git: `rev-parse` only. |
| **Storage** | None. Only a transient lock folder under `HERDR_PLUGIN_STATE_DIR`. |
| **Testing** | Q-live-014, added to `tests/herdr_live.sh` and `herdr_live.lua`; the 012 regression (diff plus Q-live-012); dogfooding ([validation guide](quickstart.md)). No offline suite changes, because no core Lua changes. |
| **Target Platform** | macOS, the Herdr TUI 0.9.5. |
| **Project Type** | A Neovim plugin, plus a Herdr TUI plugin package in its own folder. |
| **Performance Goals** | A key press shows the tab in about 1 s: one snapshot read plus one or two Herdr calls. Neovim's own start-up time is extra. |
| **Constraints** | Never touch the maintainer's Herdr session in tests. Do not edit the developer's Herdr config. Leave `herdr-app/` byte-for-byte unchanged. |
| **Scale/Scope** | Five or six small files, about 150 lines in all. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass. No artifact is written. | Unchanged. The plugin only launches the dashboard. |
| II: local-first | Pass | Neovim stays the interface. The plugin runs where the Herdr server runs. Agents stay local through Herdr. Remote sessions are out of scope (R9). |
| III: deterministic coordination | Pass | No plugin state. Each press re-reads the snapshot (R3), as 004 does. Pane ownership is confirmed by Herdr (`plugin pane focus`), not inferred. |
| IV: bounded autonomy | Pass | No SpecForge action is performed by the plugin (FR-006). Its only effects are focusing, opening a tab and, if one is missing, creating the main checkout's workspace. All of them are listed in the README. Agent actions still go through the dashboard's confirmations and audit. |
| V: isolation and security | Pass | Snapshot text is untrusted: only IDs, paths and labels are used, and paths are compared after resolving symlinks. No network and no secrets. The README lists every command, because Herdr does not sandbox plugins. Q-live runs under an isolated HOME (FR-013). |
| VI: evidence-based completion | Pass | Q-live-014, the 012 regression and dogfooding cover every FR and SC (quickstart). At most two reviews. |
| VII: replaceable integrations | **Conditional** before research: plugin capabilities were unverified. | **Pass.** Every capability used was checked live on Herdr 0.9.5: tab placement, pane lifetime, cross-workspace `plugin pane focus`, worktree provenance and config-level `plugin_action` keys (R1–R5). The plugin uses only Herdr's published plugin manifest and CLI, with no fork or patch. The core does not depend on the plugin (FR-001). The new code is justified by FR-004. |
| VIII: incremental delivery | Pass | Smallest design: no installer, no state file, no core change. It will be dogfooded on SpecForge itself. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Plugin contract](contracts/tui-plugin.md) · [Validation guide](quickstart.md)

### Source code (repository root)

```text
herdr-plugin/                  # new: the TUI plugin package (FR-001)
├── herdr-plugin.toml          # manifest (contract)
├── bin/open                   # sh: checks for nvim, runs lua/open.lua
├── lua/open.lua               # project → main workspace → focus or open tab
└── README.md                  # install, key block, commands run, limitations
herdr-app/                     # unchanged (FR-011)
lua/specforge/                 # unchanged (R7)
tests/
├── herdr_live.sh              # + links herdr-plugin under the isolated HOME
└── herdr_live.lua             # + Q-live-014
README.md                      # + "Using SpecForge with Herdr": plugin (TUI) or mod (app) (FR-014)
VISION.md                      # + 014; Evidence Hooks → 015 (FR-015)
```

## Risks

| Risk | Effect | Response |
| --- | --- | --- |
| Plugin v1 is "an early interface" and may change | The plugin breaks on a Herdr upgrade | `min_herdr_version` pins the version checked. Q-live-014 runs after every Herdr upgrade, as Q-live already does. |
| The developer renames the SpecForge pane | A second tab opens | Stated in the plugin README as a limitation |
| A double press races | Two tabs | A `mkdir` lock (R3), checked in Q-live-014 |
| `prefix+f` is taken in the developer's config | The key does nothing new | The README says to pick another key in the same block. The developer's binding is never changed. |
| Testing a GitHub install needs a pushed branch or the merge | US2's GitHub path is unchecked before then | Q-live uses `link`. The GitHub install is checked in dogfooding, and the maintainer picks the source (R8). |

## Complexity Tracking

None.

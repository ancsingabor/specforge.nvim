# Research: Find the Project from the Focused Pane's Folder

**Feature** 015-specforge-pane-revinements · **Date** 2026-12-17

Sources:
- Herdr's source at tag `v0.9.5` (`src/app/api/plugins/context.rs`, `src/app/api/plugins/mod.rs`, `src/pane.rs`) and its documentation at that tag (`docs/preview/…/plugins.mdx`, `cli-reference.mdx`, `configuration.mdx`, `data/config-reference.json`).
- `herdr … --help` on the installed binary (0.9.5).
- Live probes against Herdr 0.9.5, run as a headless `herdr server` under a temporary HOME with every `XDG_*` folder isolated, as `tests/herdr_live.sh` does. The probe plugin had one action that saved `HERDR_PLUGIN_CONTEXT_JSON`, and two message panes (popup and overlay). The maintainer's session was only read: `herdr plugin log list` and `herdr api snapshot`.

## R1 — What `workspace_cwd` really is (FR-001, FR-002) → spec correction

**Finding** (source, `context.rs` at v0.9.5): a key press builds the context on the server (`current_plugin_context("keybinding")`), and so does a CLI invoke. Both reach `plugin_context_from_parts`:

```
workspace_cwd    = focused_pane.cwd  or  default_cwd_for_workspace(ws)
focused_pane_cwd = focused_pane.cwd
```

So `workspace_cwd` is **not** the folder the workspace was created in. It is the focused pane's recorded folder. It falls back to the workspace's default folder only when the pane has no recorded folder, and then `focused_pane_cwd` is empty.

**Confirmed live**: one workspace in `plain/`, a second tab, `cd plain/repo` in it, then invoke: `workspace_cwd` and `focused_pane_cwd` were both `plain/repo`.

**Consequence**: the spec as written, "fall back to `focused_pane_cwd`", would change nothing on Herdr 0.9.5. Whenever `focused_pane_cwd` is set, `workspace_cwd` already holds the same value. See R2 for the case that really fails.

## R2 — Why the pane's recorded folder can be stale (FR-001)

**Finding** (source, `pane.rs` at v0.9.5): `Pane::cwd()` returns the folder the shell reported with OSC 7 if there is one (`reported_cwd`), and reads the shell process's folder only otherwise. `Pane::foreground_cwd()` always reads the folder of the pane's foreground process group leader, falling back to the shell's own folder. The snapshot gives both as `cwd` and `foreground_cwd`.

**Reproduced live**: in a pane of a workspace in `plain/`, `printf '\033]7;file://localhost/…/plain\007'`, then `cd plain/repo`:

| Field | Value |
| --- | --- |
| snapshot `cwd` | `…/plain` (stale) |
| snapshot `foreground_cwd` | `…/plain/repo` |
| context `workspace_cwd` | `…/plain` (stale) |
| context `focused_pane_cwd` | `…/plain` (stale) |

This is the failure the maintainer saw: the action read `~/Munka`, which is not in Git, and stopped. The failing session no longer exists, and its log does not keep the context, so the cause is inferred, not observed. The maintainer's shell files do not emit OSC 7 themselves, so another program in the pane may have. The design covers both possible causes: a stale report, and no recorded folder at all.

**Decision**: candidate folders, tried in this order; the first that gives a root wins:

| # | Folder | Source logged |
| --- | --- | --- |
| 1 | Herdr's worktree record for the workspace (`worktree.repo_root`, as in 014) | `workspace` |
| 2 | context `workspace_cwd` | `workspace` |
| 3 | snapshot `foreground_cwd` of the context's `focused_pane_id` | `pane` |
| 4 | context `focused_pane_cwd` | `pane` |

Each folder is resolved with `realpath` first. A folder that does not resolve, or where `git rev-parse` fails, is skipped. Git runs only `rev-parse`, as today. Candidate 4 equals candidate 2 on Herdr 0.9.5, but it costs nothing and keeps the order right if a later Herdr separates the two. Duplicates are tried once.

**Rationale**: keeps 014's behaviour wherever 014 found a root (FR-002), and adds the only folder that follows `cd` (FR-001). The snapshot is already read before the root is needed, so this adds no Herdr call.

**Alternatives considered**:
- Prefer the foreground folder over `workspace_cwd`. It is more often right after a stale report, but it changes the result for existing workspaces, which FR-002 forbids.
- `herdr pane get <focused_pane_id>`: one more call, for the same data the snapshot already holds.
- Asking the maintainer to stop the OSC 7 report: it is not SpecForge's to change, and the cause is not certain.

## R3 — How notifications appear in Herdr 0.9.5 (FR-007)

**Findings**:
- `herdr notification show` uses the `[ui.toast]` delivery setting (`cli-reference.mdx`).
- The default of `ui.toast.delivery` is `"off"` (`config-reference.json`). The maintainer's `config.toml` has no `[ui.toast]` table, so notifications are off.
- Live, with the default: `notification show` answers `{"shown": false, "reason": "disabled"}` and exits 0.
- With `delivery = "herdr"`, Herdr still suppresses toasts for the active tab (`configuration.mdx`).

**Decision**: notifications are kept (the clarification says both), and the action logs their result, for example `notification not shown: disabled`. The popup (R4) is what makes the message visible.

## R4 — The message popup (FR-007, clarification)

**Findings** (live):
- A manifest pane with `placement = "popup"`, `width` and `height` is accepted by `plugin link` with no warnings. `herdr plugin pane open --plugin … --entrypoint …` opens it and answers `{"type": "ok"}`. It also works on a headless server with no client attached.
- The installed binary's `--help` lists only `overlay, split, tab, zoomed` for `--placement`, but `--placement popup` is accepted. The plugin does not rely on the override: the placement is in the manifest.
- `--env KEY=VALUE` passes the message whole, including spaces and quotes.
- The popup's environment has `HERDR_PLUGIN_ROOT`, `HERDR_PLUGIN_STATE_DIR`, `HERDR_BIN_PATH` and `HERDR_SOCKET_PATH`. It has no `HERDR_PANE_ID` (documented). It runs in the plugin folder when no `--cwd` is given.
- The popup adds no pane or tab to the snapshot. It closes when its command exits.
- Only one popup can be open. A second open while one is showing returns `ui_busy`. After the first exits, a new one opens.
- Documented: the popup gets all terminal input, including Escape. Opening returns `ui_busy` while Settings, Copy mode or another modal is open.

**Decision**:
- A new pane entrypoint `message` with `placement = "popup"`, a fixed small size, and `command = ["sh", "<root>/bin/message"]`. The command must use `$HERDR_PLUGIN_ROOT` (014 R1). It is written as `sh -c 'exec sh "$HERDR_PLUGIN_ROOT/bin/message"'`, because manifest commands are not expanded by a shell.
- `bin/message` is POSIX `sh`, so it works when Neovim is missing (the spec's assumption). It prints `SpecForge`, the message from `SPECFORGE_MESSAGE` and `Press any key to close`. It reads one key in raw mode (`stty -icanon -echo min 1`, `dd bs=1 count=1`), restores the terminal and exits, which closes the popup.
- Untrusted text: the message can hold folder paths that came from Herdr. `bin/message` deletes control characters (`tr -d '\000-\010\013-\037\177'`) before printing, so a crafted folder name cannot send terminal escapes.
- Both `lua/open.lua`'s stop path and `bin/open`'s missing-Neovim path call the notification and then the popup. If the popup answers `ui_busy` or fails, the action logs that and does nothing more: the notification and the log are the fallback.

**Alternatives considered**:
- An overlay pane: it is a real pane (it has an ID and is listed), it replaces the focused pane's view, and if the action dies it can be left behind. The popup leaves nothing.
- Auto-closing after a timeout: not asked for. A popup that waits for a key cannot be missed.
- Turning on `ui.toast` for the developer: FR-002 of 014 forbids editing the developer's Herdr config. The README mentions the setting instead.

## R5 — Logging the source (FR-008)

**Decision**: the existing line `focused <ws> root <root> registered <bool>` gains `source workspace|pane`. When no candidate gives a root, one line lists what was tried, for example `no root: workspace /Users/x/Munka (not in Git), pane /Users/x (not in Git)`, before `stopped: …`. Paths are logged as given after `realpath`, which is how 014 logs the root.

## R6 — Testing (Constitution VI, VIII)

**Decision**: extend Q-live-014 in `tests/herdr_live.lua` with a Q-live-015 block, under the same isolated server:
1. A workspace in a non-Git folder, a pane there that reports an old folder with OSC 7 and then `cd`s into a registered project: the invoke shows that project's SpecForge tab, and the log says `source pane` (SC-001, US1).
2. The same with an unregistered repository: a tab opens in the focused workspace, starting in that repository, and no workspace is created (FR-004).
3. A workspace in a registered project, with the pane `cd`'d into another repository: the result is the workspace's project, and the log says `source workspace` (SC-002, US2).
4. A pane inside a linked worktree of a registered project, in a non-Git workspace: the root is the main checkout (US1 scenario 3).
5. Neither folder in Git: no tab or workspace is added, the log says `no root` and `popup ok`, and the notification result is logged (US3, SC-004).

No offline suite changes, because SpecForge's Lua core does not change. The popup's look and its any-key close (SC-003) are checked by hand at dogfooding: a headless server has no screen.

## R7 — Spec and contract changes

- Spec correction (applied): Context, FR-001, Key Entities and Assumptions now name the foreground folder (R1, R2).
- 014's contract (`specs/014-specforge-as-tui-plugin/contracts/tui-plugin.md`) stays as the record of 014. This slice's [contract](contracts/tui-plugin.md) lists only what changes: the new pane entrypoint, the root search order, the stop path and the log lines.

# Implementation Plan: Find the Project from the Focused Pane's Folder

**Feature** 015-specforge-pane-revinements · **Date** 2026-12-17 · [Specification](spec.md)

## Summary

`prefix+f` stops with "SpecForge needs a workspace in a Git repository" in a general workspace whose pane has `cd`'d into a project, and the developer never sees the message. Research found two causes in Herdr 0.9.5:

- **The folder is stale** (R1, R2). Herdr fills both `workspace_cwd` and `focused_pane_cwd` with the pane's *recorded* folder. That folder prefers an old OSC 7 report over where the shell really is. Only the snapshot's `foreground_cwd`, read from the process, follows `cd`. Falling back to `focused_pane_cwd`, as the spec first said, would change nothing.
- **Notifications are off by default** (R3). `ui.toast.delivery` defaults to `"off"`, and the maintainer's config does not set it. `notification show` answers `shown: false, reason: disabled`.

The design:

- **Root search (FR-001, FR-002, FR-005):** `lua/open.lua` tries four folders in order: the workspace's worktree record, `workspace_cwd`, the focused pane's `foreground_cwd` from the snapshot it already reads, then `focused_pane_cwd`. The first that gives a Git root wins. Every folder is resolved with `realpath`, and Git runs only `rev-parse`, as today. The workspace's folders come first, so existing workspaces behave as in 014.
- **After the root (FR-003, FR-004):** unchanged, except that an unregistered repository's tab starts in the folder that gave the root.
- **Visible stops (FR-006, FR-007):** a new popup pane entrypoint, `message`, runs a short POSIX `sh` script, `bin/message`. The script prints the message with control characters removed and closes on any key. Every stop sends the notification as before, then opens the popup. `bin/open`'s missing-Neovim stop does the same, since the popup needs no Neovim.
- **Log (FR-008):** the root line gains `source workspace|pane`. A failed search logs each folder tried and why it failed, and the notification and popup results are logged.
- **Docs (FR-009):** the plugin README explains where the key finds the project, mentions `ui.toast`, and lists the new commands.

**Spec correction made at planning** (already applied in spec.md, R1–R2): Context, FR-001, Key Entities and Assumptions now name the focused pane's foreground folder. The failing session could not be reconstructed, so the stale report is the inferred cause. The design also covers the other possible cause, a pane with no recorded folder.

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | Lua run by `nvim --clean -l` (Neovim 0.10+), and POSIX `sh`. Both are already used by the plugin. |
| **Primary Dependencies** | Herdr TUI 0.9.5 through its CLI: `api snapshot` (now also `foreground_cwd`), `plugin pane open` (now also the popup), `notification show`. Git `rev-parse` only. |
| **Storage** | None new. |
| **Testing** | Q-live-015 in `tests/herdr_live.lua` (five cases, research R6), the existing Q-live-014 unchanged, and dogfooding for the popup's look and any-key close. No offline suite change, because SpecForge's core Lua does not change. |
| **Target Platform** | macOS, Herdr TUI 0.9.5 |
| **Project Type** | A Neovim plugin, plus its Herdr TUI plugin package (`herdr-plugin/`) |
| **Performance Goals** | No extra Herdr call to find the root. At most two extra `git rev-parse` calls on a miss. The popup appears in under 2 s (SC-003). |
| **Constraints** | Do not edit the developer's Herdr config (014 FR-002). Keep 014's results where 014 found a root (FR-002). Never test against the maintainer's Herdr session. |
| **Scale/Scope** | About 60 changed lines in `lua/open.lua`, a new `bin/message` of about 15 lines, a few lines in `bin/open`, one manifest block, and README and test changes. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass | Unchanged. The plugin writes no artifact. |
| II: local-first | Pass | Unchanged |
| III: deterministic coordination | Pass | Still stateless per press. The root comes from Herdr's process-derived folder instead of a possibly stale report, and the log records which source decided. |
| IV: bounded autonomy | Pass | The plugin's effects grow by a popup only. A root from the pane leads to the same actions as 014: a workspace is created only for a registered project. |
| V: isolation and security | Pass, to check | **Pass.** Both folders are untrusted: `realpath`, then read-only `rev-parse`. The pane's folder is one the developer chose by working there. Message text is cleaned of control characters before printing (R4). No network. Tests use an isolated HOME. |
| VI: evidence-based completion | Pass | Q-live-015 maps to FR-001 to FR-008 and SC-001, SC-002 and SC-004. Dogfooding covers SC-003 and SC-005. At most two reviews. |
| VII: replaceable integrations | **Conditional**: `focused_pane_cwd` and popup behaviour unverified | **Pass.** Checked against Herdr 0.9.5's source and live: context fields (R1), stale recorded folders (R2), notification delivery (R3) and popup placement, environment and lifetime (R4). Only the published manifest and CLI are used. |
| VIII: incremental delivery | Pass | Smallest change: one search order, one popup. It is dogfooded on the maintainer's own `~/Munka` workflow. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Contract changes](contracts/tui-plugin.md) · [Validation guide](quickstart.md)

```text
specs/015-specforge-pane-revinements/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/tui-plugin.md
├── checklists/requirements.md
└── tasks.md            # /speckit-tasks
```

### Source code (repository root)

```text
herdr-plugin/
├── herdr-plugin.toml   # + [[panes]] message (popup); version 0.2.0
├── bin/open            # missing-Neovim stop also opens the popup
├── bin/message         # new: prints the cleaned message, closes on any key
├── lua/open.lua        # root candidates + source; stop → notification + popup; log lines
└── README.md           # where the key looks, ui.toast, new commands (FR-009)
tests/
└── herdr_live.lua      # + Q-live-015 (five cases)
lua/specforge/          # unchanged
herdr-app/              # unchanged
```

## Risks

| Risk | Effect | Response |
| --- | --- | --- |
| A stale recorded folder that **is** in Git (an old OSC 7 report inside repository A, pane now in repository B) | The workspace's candidate wins, and A's tab opens | Accepted. FR-002 makes the workspace's folder win. It is logged with `source workspace`, so it is easy to diagnose. Recorded as a limitation in the README. |
| The popup is refused (`ui_busy`) while Settings, Copy mode or another popup is open | The message is not shown | Logged as `popup failed: ui_busy`. The notification is still sent. Rare, because the key press itself closes most modals. |
| `--placement popup` is missing from the 0.9.5 binary's `--help` | Possible change in a later Herdr | The placement is set in the manifest, which the docs cover. Q-live-015 case 5 checks `popup ok` after every Herdr upgrade. |
| Root cause not observed | The fix might miss the maintainer's real case | Both possible causes (stale report, no record) are covered. Dogfooding step 1 repeats the reported workflow. |

## Complexity Tracking

None.

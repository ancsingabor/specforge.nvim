# Validation Guide: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · [Specification](spec.md) · [Dashboard contract](contracts/dashboard.md) · [Herdr contract](contracts/herdr.md)

## Prerequisites

- Neovim 0.10+ (developed on 0.12.2), Git, macOS or Linux.
- For the live checks: Herdr 0.9.5 (`herdr --version`).
- Never use the maintainer's own state or Herdr session. The suites set every `XDG_*` folder and `HERDR_SOCKET_PATH` to temporary paths.

## Run

```sh
nvim --headless --clean -l tests/start_any.lua   # T1–T10
tests/offline.sh                                 # every offline suite, now including start_any
tests/herdr_live.sh                              # adds Q-live-017
```

## Offline cases (`tests/start_any.lua`)

Fixture: isolated state folder, a scratch Spec Kit repository `proj` (main branch with `specs/001-base`), registered. Worktrees made with plain `git worktree add`: `proj-002` on branch `002-alpha`, `proj-003` on branch `003-beta`, `proj-misc` on branch `misc` (no own feature), and `proj-gone` (folder deleted, so prunable). The fake Herdr server from `tests/support.lua`, with `pane.process_info` and a settable visible screen per pane.

| Case | Steps | Expected | Covers |
| --- | --- | --- | --- |
| T1 | Open the dashboard. | `proj-002` and `proj-003` are dimmed rows under `proj` with `· 1 feature`; `proj-misc` and `proj-gone` are not listed. The Git calls are those 010 already makes (spy on `workspaces._git_calls`); no registry record was written; no file outside the four worktree folders and the registry was opened (spy on `uv.fs_open`). | FR-001, FR-002, FR-003, SC-001, SC-006 |
| T2 | `w`, `A`, `X`, `<CR>` on the `proj-002` row. | Each says `… is not registered: press a …`; no Herdr request; no log record. | FR-001a |
| T3 | `a` on `proj-002`, decline. Then `a`, confirm. | Decline: `cancelled` record, no registry change. Confirm: one registry record equal to what `a` + path writes; one `register` record with one `ok` step; `proj-002` is now a normal worktree row; `proj-003` still dimmed. | FR-004, FR-005, FR-006, FR-015 |
| T4 | Make `proj-003` fail validation (remove its `.specify` after listing), add `proj-004` on `004-gamma`, refresh, `D` on `proj`, confirm once. | The dialog names 2 worktrees; `proj-004` is registered; the record is `partial` with the failing path named; the message names it. | FR-004, FR-005, FR-016, SC-002 |
| T5 | Hold the action token (start a fake slow action), press `D`. | Refused: `another action is running`; nothing registered. | FR-014 |
| T6 | Main checkout with no `specs/` (separate fixture `proj2` whose features exist only on worktree branches), one worktree registered and one dimmed. | The main checkout's line reads `No features here; 2 in worktrees below.` With no feature worktrees, the old line is shown. | FR-007 |
| T7 | `A` on `002-alpha` (registered, no workspace), agent `claude` configured, confirm once. | Requests in order: `worktree.open`, `workspace.report_metadata`, `agent.start` with `pane_id` = the returned root pane, `workspace.focus`. No `tab.create`, no `pane.send_*`. One `start_agent` record. With `SF_REPEAT=10`, 10 of 10. | FR-008, FR-012, FR-015, SC-003 |
| T8 | As T7 but `agent.start` fails with `unsupported_agent_kind`. Then `A` again with a fixed kind. | First: `partial`, workspace kept, message says `Press A again …`. Second: first pane passes all checks; `agent.start` in that pane; no `tab.create`. | FR-016a, FR-009 |
| T9 | `A` with a workspace whose first pane (a) runs an agent, (b) has a foreground process other than the shell, (c) shows `% git sta` on its last line, (d) `pane.process_info` errors, (e) its tab has two panes. | Each adds a tab (`tab.create`), never sends to the first pane; the `first_pane` step's `skipped` names the reason. Then a second `A` on the T7 feature adds a second tab with a second agent (with `SF_REPEAT=10`, 10 of 10). | FR-010, FR-011, SC-004, SC-005 |
| T10 | No agent configured; and separately Herdr absent. `A` on a feature without a workspace. | Today's refusals; no workspace opened, no Herdr request. | FR-013 |

## Live check (Q-live-017, `tests/herdr_live.lua`)

On an isolated headless Herdr server and a scratch repository, with the fake agent kind used by Q-live-005:

1. `worktree.open` on a plain-git worktree returns `root_pane.pane_id`; once the shell is ready, the first pane decision gives `reuse = true` (research R5 (a)).
2. `pane.send_text` of `echo hi` without Enter: check 4 fails (R5 (b)).
3. Run `sleep 30` in the pane: check 3 fails (R5 (c)).
4. With unsubmitted text at the prompt, call `agent.start` once and record what Herdr does (R5 (d)) in `research.md`.

## Dogfooding (SC-008)

On SpecForge itself: create a worktree with `git worktree add` for a real feature branch, see it dimmed, register it with `a`; press `A` on a feature without a workspace and work with the agent; press `A` again for a second agent. Record the results in `verification.md`.

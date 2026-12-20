# Implementation Plan: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · **Date** 2026-12-20 · [Specification](spec.md)

## Summary

Two findings from the 2026-12-19 playground (P2, P5). Worktrees made outside SpecForge are invisible under their registered project, and `A` refuses a feature without a workspace or adds a second tab next to `w`'s blank shell.

The design:

- **Unregistered worktrees (FR-001–FR-003, FR-001a):** the dashboard already reads `git worktree list` for every registered checkout (010). A pure function picks, from that list, the linked worktrees with no registry record, an existing folder and at least one *own feature* (branch or Spec Kit current feature). They are drawn as dimmed `unregistered` rows under their project. The only new reads are `.specify` and `.specify/feature.json` inside those worktrees (R1, R2).
- **Registering (FR-004–FR-006, FR-014, FR-015):** `a` on a dimmed row and the new key `D` open one confirmation. Then a new `register` action, under the 006 action token, writes the same record `a` writes and logs one step per path. It does not need Herdr (R3).
- **The "No features" line (FR-007):** `No features here; N in worktrees below.`, with N the distinct own features of the project's registered and dimmed worktrees (R6).
- **`A` without a workspace (FR-008, FR-012, FR-013, FR-016a):** runs `open` with one more step, `agent.start` in the root pane that `worktree.open` / `worktree.create` return. One confirmation, one action, one log record, no extra tab, nothing typed. If the agent fails, the workspace stays and the message says to press `A` again (R4).
- **`A` with a workspace (FR-009–FR-011):** a new `first_pane` step decides, inside the action, whether the first pane is an idle, empty shell. It uses four read-only checks: the only pane of the first tab, no agent, no running command (`pane.process_info`), and nothing typed after the prompt (`pane.read`). Any doubt adds a tab as today. This is best-effort, with its limits stated in R5.

**Spec correction at planning (R2):** the assumption that defined "holds a Spec Kit feature" as "has a feature folder under `specs/`" was wrong, because feature folders are committed and every worktree holds them. It now uses the own-feature test, and FR-007's N counts own features. Stories, clarifications and acceptance are unchanged.

## Technical Context

| Topic | Design |
| --- | --- |
| **Language/Version** | Lua in Neovim 0.10+ (developed on 0.12.2), using `vim.uv`. |
| **Primary Dependencies** | Git (read-only, calls already made by 010; none added). Herdr 0.9.5 socket API: adds the read method `pane.process_info`. It newly uses the `root_pane` of `worktree.open`, already in its 0.9.5 result (schema). |
| **Storage** | None new. Registry record unchanged. `actions.jsonl` gains the action `register` and the step `first_pane`, in the 005 record shape. |
| **Testing** | New offline suite `tests/start_any.lua` (T1–T10), added to `tests/offline.sh`. The fake server in `tests/support.lua` gains `pane.process_info` and per-pane visible screens. Live Q-live-017 in `tests/herdr_live.lua`. Existing suites stay green. Dogfooding covers SC-008. |
| **Target Platform** | macOS (primary) and Linux, with Herdr TUI 0.9.5. |
| **Project Type** | A Neovim plugin (`lua/specforge/`). The Herdr TUI plugin package does not change. |
| **Performance Goals** | Listing dimmed rows adds no Git call and at most two small file reads per unregistered worktree per refresh. The `first_pane` decision adds two Herdr reads (under 1 s together) to `A`. |
| **Constraints** | Listing never writes, registers or opens anything (FR-002). Reads stay inside Git's worktree list of a registered project. Registering works without Herdr; workspace actions keep `gate()`. Nothing is ever typed into an existing pane. Tests never touch the maintainer's state or Herdr session. |
| **Scale/Scope** | About 150 lines in `dashboard.lua`, 120 in `workspaces.lua`, 3 in `herdr.lua`, 1 in `ui.lua`, plus a test suite of about 350 lines and about 60 lines in `tests/support.lua` and `tests/herdr_live.lua`. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I: artifact integrity | Pass | Unchanged. No artifact or derived text changes. |
| II: local-first | Pass | Unchanged. Local Git and Herdr only. |
| III: deterministic coordination | Pass | **Pass.** Every action re-reads Git and a fresh snapshot after its steps (`run_co`), reports `partial` honestly and never retries (FR-016, FR-016a). The first pane decision is made inside the action, on fresh reads. |
| IV: bounded autonomy | Pass, to check | **Pass.** Each registration and each `A` is confirmed by the developer and logged with `developer: confirmed dialog`. Listing registers nothing. The only input sent is `agent.start` in a pane the four checks found idle and empty, or in a new tab. No `pane.send_*` is used. |
| V: isolation and security | **Conditional:** reading unregistered worktrees | **Pass.** "Discovery MUST stay within user-approved directories." Registering a project approves its repository; its worktree list comes from Git of that approved project, and the spec's requirement names exactly that boundary. Reads inside an unregistered worktree are limited to `.specify` (listing) and `.specify/feature.json` (64 KiB cap), both resolved inside the worktree with the existing boundary checks (R2). Tests use isolated `XDG_*` folders, scratch repositories and the fake Herdr server. |
| VI: evidence-based completion | Pass | T1–T10 and Q-live-017 map to FR-001 to FR-016a and SC-001 to SC-007 ([quickstart](quickstart.md)). Dogfooding covers SC-008. The first pane decision is marked **best-effort**, with its limits stated in R5 at specification time. At most two reviews. |
| VII: replaceable integrations | **Conditional:** pane state from Herdr | **Pass, with one live check.** Every Herdr method and field used is in the 0.9.5 schema ([contract](contracts/herdr.md)). Q-live-017 checks the four checks and records what `agent.start` does with typed text. If check (a) cannot pass, Story 3 ships disabled, which FR-011 allows. |
| VIII: incremental delivery | Pass | Smallest change: one derived row kind, one action, one option on `open`, one step on `start_agent`. Dogfooded on SpecForge. |

No violation. No exception is needed.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Dashboard contract](contracts/dashboard.md) · [Herdr contract](contracts/herdr.md) · [Validation guide](quickstart.md)

```text
specs/017-start-work-on-any-feature/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── dashboard.md
│   └── herdr.md
├── checklists/requirements.md
└── tasks.md            # /speckit-tasks
```

### Source code (repository root)

```text
lua/specforge/
├── workspaces.lua  # + own_features(w, current); + read_unregistered(repo, members, cb): .specify + feature.json of candidates;
│                   #   + register_worktrees(project, paths, cb): action 'register' under the 006 token, one step per path;
│                   #   open(): opts.agent → root_pane from worktree.open/create, step_agent before focus, FR-016a hint;
│                   #   start_agent(): no workspace → open(..., {agent}); else first_pane step (4 checks) then tab only if needed;
│                   #   describe(): 'first pane' and 'Press A again' texts; AUTH.register
├── dashboard.lua   # tree(): unregistered rows per repo group; render: dimmed row, "No features here; N in worktrees below.";
│                   #   a on a dimmed row, new D; w/A/X/<CR> explain on dimmed rows; A without workspace → open_feature with agent
├── herdr.lua       # + 'pane.process_info' in the read allow-list
└── ui.lua          # + { 'SpecForgeUnregistered', 'SpecForgeDim' } in STYLES
tests/
├── start_any.lua   # new offline suite, T1–T10
├── support.lua     # fake server: pane.process_info, per-pane visible screens, worktree.open root_pane (exists)
├── offline.sh      # runs tests/start_any.lua
└── herdr_live.lua  # + Q-live-017
README.md           # one paragraph: dimmed worktrees, a / D, A on any feature
```

**Structure decision:** the change stays inside the existing modules. `workspaces.lua` owns every action and the action log, so registration from the dashboard moves there as an action. `dashboard.lua` owns rows and keys. `herdr.lua` stays the only module that talks to Herdr.

## Complexity Tracking

No violations to justify.

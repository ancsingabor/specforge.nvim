# Verification: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · [Specification](spec.md) · [Tasks](tasks.md)

**Status:** implemented and dogfooded (T001–T027); finding D1 fixed. Review 1 is still to come.

## Automated checks (2026-12-20, on top of 4b50417)

- `nvim --headless --clean -l tests/start_any.lua`: T1–T10 and T3b pass (11/11).
- `SF_REPEAT=10 nvim --headless --clean -l tests/start_any.lua`: **10 of 10** for T1 (dimmed rows, no extra Git call, no file read outside the project and its worktrees), and **10 of 10** for T7 (one dialog, `worktree.open` → `workspace.report_metadata` → `agent.start` in the root pane → `workspace.focus`, nothing typed) together with its second `A` (a second agent in a new tab). 29/29 cases pass (SC-001, SC-003, SC-004).
- `sh tests/offline.sh`: every offline suite passes, network denied (observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 16, usage 23, sync 9, start_any 11; release.sh C1–C6), exit 0.
- `sh tests/herdr_live.sh` against an isolated Herdr 0.9.5: every Q-live check passes, including the new Q-live-017. What it found is recorded under R5 in [research](research.md): the decision reuses a fresh workspace's first pane on the default `zsh` prompt, and refuses it when text is typed or `sleep 30` runs. `agent.start` runs text that is typed but not submitted, followed by its own command. Story 3 ships enabled.

### Changes to existing tests

- `tests/workspaces.lua` W6: 008's refusal (`002-b has no workspace yet: press w …`) is replaced by 017's behaviour. `A` on a feature without a workspace now shows one dialog, `Open 002-b and start agent testagent?`. The case cancels the dialog and checks that the decline is logged and nothing is sent.
- `tests/support.lua`: the fake server keeps `tabs[]` in step with the workspaces and tabs it creates, answers `pane.process_info` (`process_info = {…}`, as in the schema), and shows an idle prompt on a pane that has no agent and no scripted screen.

### Deviations from tasks.md

- T006: the `pane.process_info` result key is `process_info`, not `process` (Herdr 0.9.5 schema, confirmed live). tasks.md is annotated.
- T021: the prompt is cleared by submitting the harmless `echo hi` (Enter) instead of `C-u`, so no key name outside those already used is needed.
- T025: the note is placed right after the 005 action table, because a line inside the table would break it.

## Dogfooding (T027, SC-008)

Done by the maintainer on 2026-12-20 in SpecForge's own repository, loading the 017 worktree, as in [quickstart](quickstart.md), "Dogfooding". The test features 018-dogfood-a, 019-dogfood-b and 020-dogfood-c were closed and their branches deleted afterwards.

| Step | Result |
| --- | --- |
| `git worktree add` on a feature branch; the worktree shows dimmed; `a` registers it | Pass. `018-dogfood-a  (not registered) · 1 feature` under specforge; `Enter` on it explained; `a` → `Register ~/Munka/specforge.worktrees/018-dogfood-a?` → a normal worktree row, `register` record logged. |
| `A` on a feature without a workspace; work with the agent | Pass. One dialog `Open 018-dogfood-a and start agent claude?`; workspace `w1Y` with claude in its first pane, no extra tab; `Opened 018-dogfood-a and started agent claude in its first pane.` |
| `A` again: a second agent in a new tab | Failed first (finding D1). After the fix: pass. `018-dogfood-a` got tab 2 with `claude-018-2`; `019-dogfood-b` (started with "Start with agent") got `claude-019-2` in tab 2; both logged `first pane not empty: an agent runs there`. |
| `w`, then `A` on another feature: the first pane is reused | Pass. `n` → `dogfood-c` → **Start** gave `020-dogfood-c` with a blank `zsh` shell (`… 020-dogfood-c %`); `A` started `claude-020` in that pane, no tab added; logged `first_pane` ok (not skipped), `agent` ok. The developer stayed in the dashboard (no focus change). |
| Idle shells the decision missed (prompt shape, right prompt, split tab) | None seen: the maintainer's default `zsh` prompt ends in `%` and passes. The typed-text case was covered live by Q-live-017, not repeated here. |

### Findings

- **D1 (bug since 005, exposed by 017's SC-004; fixed).** The second `A` on `018-dogfood-a` added tab 2, then `agent.start` was refused: `agent_name_taken: agent name claude-018 is already used`. SpecForge named every agent `<kind>-<number>`, and Herdr agent names are unique, so a second agent on a feature could never start; the blank tab stayed (result `partial`). The fake server did not enforce unique names, so W6 and T7 missed it. Fix: the agent step uses the first free name of `<kind>-<number>`, `<kind>-<number>-2`, … `-9` in a fresh snapshot, and on `agent_name_taken` (a race) tries the next one (nothing was started, so this is not a retry of a step that may have acted). The fake server now refuses a taken name; T7 checks the second agent is `claude-002-2`.

- **Focus (decided).** When `A` reuses the first pane, or adds a tab, the developer stays in the dashboard; `f` on the agent row focuses it. The maintainer decided to keep this (2026-12-20).

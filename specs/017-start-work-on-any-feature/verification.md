# Verification: Starting Work on Any Feature

**Feature** 017-start-work-on-any-feature · [Specification](spec.md) · [Tasks](tasks.md)

**Status:** accepted by the maintainer on 2026-12-20, after dogfooding (all four steps pass; D1 fixed), Review 1 (accept; L1–L3 and N1–N3 fixed in `5b05c1d`, N4 accepted) and Review 2 (confirm; R1 accepted as a limitation). Merged into `main`.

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

## Reviews

### Review 1 (independent agent, 2026-12-20, on `242c527`)

Recommendation: accept. No blockers. All suites passed for the reviewer: `sh tests/offline.sh`, `tests/start_any.lua` (11/11; with `SF_REPEAT=10`, 29/29) and `sh tests/herdr_live.sh` (Q-live-017 included). The maintainer had L1–L3 and N1–N3 fixed and accepted N4 (2026-12-20). All suites pass after the fixes (offline, `start_any` 12/12, live).

| ID | Class | Finding | Resolution |
| --- | --- | --- | --- |
| L1 | limitation | Continuation prompts pass check 4. A pane in the middle of a multi-line command (`dquote>`, `heredoc>`, bash `>`) is an "idle, empty shell" to the decision. `agent.start` then types into the unfinished command: no agent starts, the pending command is changed, and SpecForge reports success. Seen live on an isolated Herdr. This gap is not among the ones the spec lists. | Fixed: check 4 rejects a last line that is only `>` or `word>` (zsh `dquote>`, `heredoc>`, bash `>`). New T9 case: a `dquote>` screen gets a tab. It fails without the fix. |
| L2 | limitation | Race: when the workspace is closed while the "Start agent … in the workspace of …?" dialog is open, `start_agent` falls through to the open path. It then creates the worktree (and the branch), registers, tags and starts the agent, none of which that dialog named. The message also says "in a new tab". | Fixed: `A` on a feature with a workspace passes `need_workspace`; when the workspace is gone after the dialog, the action refuses (`the workspace was closed; press A again`) and creates nothing. New T11, which fails without the fix. |
| L3 | limitation | A 10th agent on one feature cannot start: the names `-2` … `-9` are all taken (`AGENT_NAME_TRIES = 9`). The blank tab stays (result `partial`). | Fixed: names go on to `-99` (`AGENT_NAME_TRIES = 99`). |
| N1 | note | When `A` opens a workspace and a step before the agent fails, the message does not say the agent was not started. | Fixed: the message adds `agent not started` when a `start_agent` action stopped before its agent step. |
| N2 | note | `Registered <path>.` shows the full path, not `~/…`. A failed path appears twice (`FAILED /x: Path does not exist: /x`). | Fixed: `Registered ~/….`, and `FAILED <path>: <reason>` names the path once; the reason is no longer cut short. T4 checks the whole text; it fails without the fix. |
| N3 | note | `register_worktrees` registers `check_project`'s realpath without checking that it equals the confirmed path (contrived: the folder is swapped for a symlink after the dialog). | Fixed: a path whose folder now resolves elsewhere fails its step (`the folder now resolves to …; not registered`). |
| N4 | note | The dimmed rows are re-read after every checkout's Git read, so a refresh may rescan candidates several times. The cost is small, and the reads stay within FR-002. | Accepted by the maintainer: the reads are cheap and stay within FR-002. |

### Review 2 (independent agent, 2026-12-20, on `5b05c1d`)

Recommendation: confirm. All suites passed for the reviewer: `tests/start_any.lua` 12/12, `sh tests/offline.sh` (exit 0) and `sh tests/herdr_live.sh` (exit 0, Q-live-017 ok). The regression tests for L1 (T9 `dquote>` case), L2 (T11) and N2 (T4) each fail with the 242c527 code. L3, N1 and N3 were confirmed by code reading and scratch probes. Usual prompts still pass check 4: `user@host %`, `$`, `bash-5.2$`, `❯`, `~/proj >`, `root#`, `λ`, `➜`.

| ID | Class | Finding | Resolution |
| --- | --- | --- | --- |
| R1 | limitation | Caused by the L1 fix. A prompt made only of letters, digits, `_` or spaces followed by `>` (`proj >`, `gabor >`, a bare `>` as PS1) now counts as a continuation prompt, so `A` adds a tab instead of reusing the idle first pane. This errs on the safe side (FR-011): nothing is typed into a wrong pane. Prompts with `@ ~ / - .` before `>`, and the maintainer's `%` prompt, still pass. | Accepted by the maintainer as a limitation (2026-12-20). |

# Verification: Herdr Agent Observer

## Implementer record (T020)

**Tested state:** the implementation of T001–T019 as committed in `133dc1e` (2026-11-30). The runs below were made on that working tree just before the commit; the Review 1 fixes are also in `133dc1e`.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, Herdr 0.9.5 (protocol 22).

| Runner | Result |
| --- | --- |
| `nvim --headless --clean -l tests/observer.lua` | 29 passed, 0 failed |
| `nvim --headless --clean -l tests/reader.lua` | 46 passed, 0 failed |
| `nvim --headless --clean -l tests/agents.lua` | 15 passed, 0 failed (3 consecutive runs) |
| `tests/offline.sh` | probe blocked; 29 + 46 + 15 passed |
| `tests/herdr_live.sh` | `herdr_live: ok (0.9.5)`, about 2 s, isolated `HOME` |

**Isolation checks:**
- The observer and reader suites were run with `HERDR_SOCKET_PATH` pointing at a decoy listener and `HERDR_PANE_ID` set, as inside a Herdr pane. The decoy received 0 bytes (T012).
- During `tests/herdr_live.sh`, the maintainer's own Herdr server kept running untouched. The temporary `HOME` was removed afterwards.

**Coverage map:**

| Case | Test |
| --- | --- |
| A1, A2 | `A1/A2: agents placed under features…` |
| A3, A4 | `A3/A4: state changes, ended and removal…` (each change measured under 2,000 ms, cursor kept) |
| A5 | `A5/A11/re-subscribe (Herdr)` and `A5/A11 (dashboard)` |
| A6 | `A6 (Herdr)` |
| A7 | `A7 (Herdr)` and `A7 (dashboard)` |
| A8 | `A8/A9: f focuses the agent pane…` |
| A9 | `A9 (Herdr)` and the final `A9` allow-list check over every request |
| A10 | `T004/A10` (pure) and `A10: hostile agent text…` (dashboard, state folder unchanged) |
| A11 | `A5/A11` (both layers) |
| A12 | `A12: a branch switch…` |
| Q-live | `tests/herdr_live.sh` steps 1–7 |

**Deviations from the task text, for the reviewers:**
- The dashboard contract gained two forms: `Herdr: connecting…` before Herdr's first answer, and `Agents: not observed (…)` under an expanded feature while Herdr is not observed. The second avoids claiming "No agent is working" without a confirmed snapshot. [contracts/observer.md](contracts/observer.md) is updated.
- `agents.place(ctx)` takes the context only. `herdr.subscribe` takes a fourth argument, `on_start`, which the state machine uses to read the snapshot only after the subscription has started.
- The Feature 001 runtime guards in `tests/observer.lua` (SC-004 and the child-session guard) now exempt one call: `vim.uv.new_pipe` made from `lua/specforge/herdr.lua`. Every other network and process call is still refused. The FR-008 source scan is unchanged and still covers only the Feature 001 files.
- The "no execution claims" check in `tests/observer.lua` ignores the Herdr line's own words "Herdr is not running".

**Observations (notes, not blockers):**
- When the dashboard opens and Herdr answers before Feature 001's refresh finishes, agents show under "Feature unknown — checkout not yet observed" for a moment, then move to their features once the refresh and the `git` branch read complete.
- The headless `herdr server` that `tests/herdr_live.sh` starts fetches agent-detection manifests from herdr.dev at startup (seen as a `curl` child). That `curl` can outlive the server by up to 15 s. This is Herdr's own behaviour. The live check is a boundary test, not an offline test, and `tests/offline.sh` does not run it.

## Dogfooding (T021)

**Result:** every SC-007 check passed: two projects, three features, a worktree, a label, blocked within about 2 s, `f`, and close and reopen. Findings F1 (UI readability, for a later slice) and F2 (a note) do not block.

**Maintainer, 2026-11-30, Herdr 0.9.5, commit `133dc1e`.** SpecForge was loaded from the working copy by lazy.nvim (LazyVim), and `:SpecForge` was run in a Herdr pane in `~/Munka/specforge` on branch `004-herdr-agent-observer`. Eight registered projects.

| Check | Result |
| --- | --- |
| Connect | `Herdr 0.9.5 · live · 0 agents` with no agent running. Correct. |
| Agent appears | Claude Code started in tab 2 (`~/Munka/specforge`). The line changed to `live · 1 agent` without a key press. |
| Placement and source | `004-herdr-agent-observer … · agents: 1 idle`, every other feature `agents: none`. Row `Agent claude (pane w3:p2)  idle  [branch]`. |
| Blocked within about 2 s | A Claude question dialog (multiple choice) showed as `agents: 1 blocked` without a key press. A permission prompt could not be used as the trigger, because the command was already allowed. |
| `f` | Jumped to tab 2, to the waiting agent. After the answer, the row went back to `idle`. |

| Close and reopen | `q`, then `:SpecForge`: the line showed `Herdr: connecting…`, then live again. The expanded rows were kept (Feature 001 remembers them for the editor session). |
| Label | `! herdr pane report-metadata "$HERDR_PANE_ID" --source manual --token specforge_feature=003`, run in the agent's pane, then a reopen: `003 … · agents: 1 idle`, `004 … · agents: none`. The label beat the branch, as designed. |
| Clearing a label | `--clear-token specforge_feature`, then a reopen: the agent went back to `004` as `idle  [branch]`. |
| Second project | Claude Code in `~/Munka/specguard`, opened as tab 3 of the `specforge` workspace: `live · 2 agents`, and the agent was placed under `specguard › 002-speckit-verification` as `idle  [current]` (from `.specify/feature.json`). Herdr's own sidebar grouped it under the `specforge` workspace, because Herdr groups by workspace and SpecForge by the agent's folder. |
| Linked worktree | `git worktree add ../specforge-003 003-refine-summarization`, Claude Code started there, and the folder registered with `a`: the maintainer confirmed that the agent appears under `specforge-003 › 003-refine-summarization` as `[branch]`, with three agents in total. |

**Findings**
- **F1 (UI, for a later slice):** the change was hard to notice. All text is the same colour, and the agent summary sits at the end of a long feature line. Ideas: colour the agent states (blocked stands out, idle muted), highlight a feature's line when it has agents, and dim the artifact rows. This is not a 004 requirement. The maintainer wants a small UI design pass later.
- **F2 (note):** Herdr's sidebar groups agents by workspace, SpecForge by the agent's folder. With several projects in one workspace the two views differ, and SpecForge's is the correct one for features. One workspace per project or feature (the north star) makes them agree.


## Independent Review 1 (T022)

**Reviewer:** a separate agent with no access to the implementer's reasoning, judging only against the spec, plan, research, data model, contracts, quickstart, tasks and constitution. All its probes used its own temporary socket. The only real Herdr it ran was the isolated `tests/herdr_live.sh`.

**State reviewed:** `10cc851` plus the uncommitted implementation (2026-11-30). Its runners: observer 29, reader 46, agents 15 passed; offline run passed; `herdr_live: ok (0.9.5)`.

**Requirements:** all FR and SC were met except FR-005 and SC-003 at the dashboard layer (B1). FR-009 was met for agent text but not for Herdr's own text (B2). SC-007 is pending dogfooding.

**Blockers**
- **B1 — After a reconnect, the old state was briefly shown as live (FR-005, SC-003).** When the first snapshot after a reconnect arrived, the dashboard showed status `live` but still rendered the agent rows built from the snapshot taken before the loss, without UNCERTAIN, for about 30 ms, until the new placement (which waits for a `git` read) finished. Probe: an agent was `working`; the stream dropped and the server stopped; it restarted with `blocked`; one frame showed `working  [label]` as live.
- **B2 — Herdr's own text in the status line was not sanitized, and a newline crashed the render.** A `ping` version of `"0.9.3\n\27[31mevil"`, or a snapshot error message `"line1\nline2"`, made `nvim_buf_set_lines` fail with "item contains newlines", and the dashboard stopped updating.

**Limitations**
- **L1:** the quickstart's three expected limitations hold as written.
- **L2:** while Herdr stays down after it was once confirmed, the last agents stay visible as UNCERTAIN, with reconnects at most 10 s apart. This matches the data model.

**Notes**
- **N1:** `herdr.stop()` did not close a request that was still waiting for its reply. Its callback was correctly ignored, but the quickstart says all connections close.
- **N2:** a transport failure on `f` was reported as "Agent pane … is gone".
- **N3:** the `git` branch read had no timeout.
- **N4:** if two placement builds overlap, an agent that ends within one build (about 30 ms) of being detected can be dropped instead of shown as `ended`.
- **N5:** `canonical()` resolves the path of agents outside every registered checkout (only path metadata, as R8 prescribes), and the in-memory ended tracking keeps their path. It is never shown.
- **N6:** `feature_directory` values like `./specs/<id>` or an absolute path fell through to "feature unknown".

**Verdict:** changes needed. Both blockers are small and local to `dashboard.lua`. The boundary module, the connection state machine, placement, the allow-list, isolation and the offline run held up, including the reviewer's churn probe with 30 events.

### Fixes after Review 1

| Finding | Fix | Regression test |
| --- | --- | --- |
| B1 | `dashboard.lua` keeps agent rows marked `UNCERTAIN — re-reading after reconnecting` (and the feature summaries `uncertain`) from any non-live status until views built from a snapshot confirmed while live replace them. | `Review 1 B1: after a reconnect no frame shows pre-loss state as live` records every frame. With the fix disabled it fails on the same frame the reviewer saw. |
| B2 | The Herdr line, and the UNCERTAIN suffix that reuses its reason, now go through `agents.sanitize`. | `Review 1 B2: multi-line text from Herdr is shown on one line` (both probes) |
| N1 | `herdr.stop()` also closes requests still waiting for a reply, without calling back. | Added to `A5/A11/re-subscribe (Herdr)`: the server sees the request's connection close, and no callback runs. |
| N2 | A transport failure on `f` now says `Cannot focus agent pane <id>: <reason>`. A server error still says the pane is gone and re-reads. | Covered by the existing A8 paths. The transport branch has no own test. |
| N3 | The `git` branch read has a 2 s timeout. A timeout counts as no branch. | none (lean) |
| N6 | `./specs/<id>` and an absolute path inside the checkout are reduced to `specs/<id>`. | `Review 1 N6: …` |
| N4, N5 | Accepted as notes. N4 needs an agent to end within about 30 ms of being detected. N5 keeps only an in-memory path that is never shown or logged, and it is dropped when the pane goes. | — |

**Runners after the fixes (base `10cc851` plus the uncommitted working tree):** observer 29, reader 46, agents 18 passed; `tests/offline.sh` passed; `herdr_live: ok (0.9.5)`.

## Independent Review 2 (T023)

**Reviewer:** a separate agent with no access to the implementer's reasoning. This was a confirmation-only review (constitution VI). Its probes ran on copies in a scratch folder, on its own sockets, and the only real Herdr it ran was the isolated `tests/herdr_live.sh`.

**State reviewed:** `10cc851` plus the uncommitted working tree (2026-11-30).

**Runners:** observer 29, reader 46 and agents 18 passed. `tests/offline.sh` passed. `herdr_live: ok (0.9.5)`.

- **B1: fixed.** The rows stay uncertain until a build from the snapshot that is current while live finishes. `herdr.lua` sets `live` only together with a new snapshot, so a snapshot from before the loss cannot clear the mark. With the fix removed, "Review 1 B1" fails on the frame Review 1 reported.
- **B2: fixed.** The version and reason text are sanitized. With the sanitizing removed, "Review 1 B2" fails and the render raises "item contains newlines" again.
- **N1: fixed.** `stop()` cancels requests still waiting for a reply. No handle is closed twice. The added check fails without the fix.
- **N2: fixed.** There is no separate test for the transport branch, as recorded.
- **N3: fixed.** On a timeout the callback still runs, so placement always completes.
- **N6: fixed and tested.**

**Problems caused by the fixes:** none. Rows do not stay UNCERTAIN while Herdr is live, and A1–A12 still pass. One harmless effect remains: if the dashboard is reopened while an `f` request is still waiting, that request's internal completion callback never runs. Nothing in the product depends on it.

**Verdict:** confirmed.

## Maintainer decision (T024)

**Accepted** by the maintainer on 2026-11-30, after dogfooding. The listed limitations are approved:
- the three expected limitations in the quickstart (R3, R5)
- Review 1 L2 (agents stay visible as UNCERTAIN while Herdr is down) and N4 (an agent ending within about 30 ms may vanish)
- dogfooding F1 (UI readability, deferred to a later UI slice) and F2 (a note).

No third review. The branch is merged into `main`.

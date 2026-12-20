# Verification: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · [Specification](spec.md) · [Tasks](tasks.md)

**Status:** accepted by the maintainer on 2026-12-20, after dogfooding (T021 steps 0–3; step 4 deferred until after the next slices), Review 1 (L1–L3 fixed in `173aba0`) and Review 2 (accept with notes; R-L1 doc fix in `fcb081e`). Merged into `main`. Open follow-ups: dogfooding step 4 (SC-007), and findings D1–D3 for later slices.

## Automated checks (2985f19)

- `sh tests/offline.sh`: every offline suite passes, including `tests/sync.lua` S1–S8 (8/8).
- `sh tests/herdr_live.sh` against an isolated Herdr 0.9.5: Q-live-005 to Q-live-016 and Q4 pass.
- Q4 finding: Herdr forwards pane focus (`FocusGained` / `FocusLost`) only while a TUI client is attached. Q4 attaches one on a pty, so research R3's 60 s fallback is not needed (research R3).

## Dogfooding (T021, 2026-12-20)

Setup: the Neovim config loads SpecForge from the 016 worktree. There are two SpecForge tabs, one in the specforge workspace and one in the bibref workspace. specforge has the judge in `show` mode.

| Step | Result |
| --- | --- |
| 0. Restart the tabs on the new code | Pass. |
| 1. `n` in the specforge tab creates `017-dogfood-sync` with an agent | Pass. The bibref tab lists it under specforge, with the agent placed `[by tag]` under its feature, not outside. |
| 2. The judge follows | Pass. The 017 agent's turn ("Which one do you want explained? …") was judged in the specforge tab, which holds the judge: "Judge (show only): asks you — no rule fits". |
| 3. Remove in the other tab | Pass. `x` on `017-dogfood-sync` in the bibref tab: the specforge tab dropped it from the tree, and its agent counts as "1 outside registered projects". |
| 4. A tab in the background for over an hour | Postponed by the maintainer until after the next slices (SC-004 is covered offline by S5/S6, live by Q4). |
| "Herdr events were missed" seen | Not seen so far; to check with step 4. |

### Findings

- **D1 (behaviour since 014, not a 016 regression).** A turn whose question only the judge found shows only in the tab that holds that project's judge lock (014 D3). The other tabs have the judge off for that project, so they list no item and count the agent as idle. Seen with a turn that ended "Tell me what you see at each step…": the specforge tab showed `Inbox (1)` and `1 waiting, 2 idle`, and the bibref tab showed `3 idle`. Questions the adapter recognises itself show in every tab. Proposed: a separate small slice in which the judge tab shares its decisions with the other tabs (with P12, showing which tab holds the judge). The maintainer decides.
- **D2 (behaviour from before 016, minor).** For a feature with no `specs/<id>/` folder yet ("not specified yet"), the judge's facts line says `could not be read (Feature folder cannot be read: broken link or vanished path)`. The missing folder is expected at that stage, but the wording suggests something is broken. Proposed: say "no feature folder yet". The maintainer decides.
- **D3 (cosmetic).** After the worktree was removed, its waiting item stays in the inbox as an agent outside registered projects (`feature unknown`), as since 006, but keeps its earlier judge mark `→ would ask` from when it was placed. No new turn of it is judged (FR-004 holds). Proposed: drop the judge mark when an item loses its placement. The maintainer decides.

## Reviews

### Review 1 (independent agent, 2026-12-20, on `27e50b3`)

Recommendation: accept after fixes (L1–L3). No blockers. All suites passed for the reviewer, offline and live, Q-live-016 and Q4 included. The maintainer had L1–L3 fixed. Each fix has a test that fails without it.

| ID | Finding | Resolution |
| --- | --- | --- |
| L1 | A false "Herdr events were missed" warning when `r` or showing the tab comes within about 100 ms of an agent event, or while an event-driven read runs: the event's own read was still pending. | Fixed: `herdr.refresh()` makes no check while a read is due or running. S8 presses `r` 0, 20 and 60 ms after an event: no warning. |
| L2 | While an ancestor folder was watched, the watch moved only when the registry folder itself had appeared. If `specforge/` appeared first (judge lock, usage, audit), the watch stayed on `nvim/` for good, and later registry changes reached other tabs only on `r` or when shown again. | Fixed: on every event and on `rewatch()`, the watch moves to the nearest existing folder. The nearest folder is searched up to `/`, so a missing `stdpath('state')` is covered too. New S9: the state folder and `specforge/` exist first, then a registration from another tab is seen, the watch moves onto the registry folder, and a later registration is seen too. |
| L3 | Expanded feature rows kept their absolute `observed` time while their checkout's read failed or was pending (FR-007). | Fixed: they show `observed <age>` in `SpecForgeStale` then. Checked in S6. |
| N1 | `herdr.refresh()` sets no pending mark, so the Herdr line shows no `last read …` during the refresh's own re-read while live. | Accepted: a local read takes milliseconds. The line has no absolute time, and it shows the age once the connection is uncertain. |
| N2 | SC-007 is open while step 4 is postponed. | Accepted: the maintainer deferred step 4 until after the next slices (see Dogfooding). |

### Review 2 (independent agent, 2026-12-20, on `173aba0`)

Recommendation: accept with notes. No blockers and no code defects. All suites passed for the reviewer, offline (`sync` S1–S9) and live (Q-live-016, Q4). Every Review 1 fix is confirmed with its test. Also confirmed: the watch's search always ends, the watch cannot move back and forth, nothing leaks on a move, and the debounce still fires after a move. The L3 offsets are byte-correct, and N1, N2 and the deferred step 4 are reasonable.

| ID | Finding | Resolution |
| --- | --- | --- |
| R-L1 | The contract, research and data model still described the watch and the missed-event check from before the Review 1 fixes. | Fixed: contracts/refresh.md, research R2 and R4, and data-model "Registry watch" now say the watch moves to the nearest existing folder on every event and on `rewatch()`, and that a refresh makes no check while an event-driven read is due or running. |
| R-N1 | On Linux (inotify), if the registry folder is deleted and recreated with no `r` or shown-again refresh in between, the watch stops seeing it. macOS (FSEvents) is not affected. | Accepted: it needs a manual deletion, and `r` and showing the tab still heal it. |
| R-N2 | With the L1 skip, a missed event can go unreported when an event-driven read takes in the new state first (the data stays correct). In theory, a false warning is possible in a window of a few milliseconds during the stream switch. It was not reproduced. | Accepted: the warning is a dogfooding diagnostic only. |

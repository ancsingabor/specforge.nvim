# Verification: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · [Specification](spec.md) · [Tasks](tasks.md)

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

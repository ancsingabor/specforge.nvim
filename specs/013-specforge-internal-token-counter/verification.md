# Verification: SpecForge's Internal Token Counter (013)

**Status:** implemented, dogfooded with the maintainer (SC-007), and ready for Review 1.

**Tested commit:** `ae3f185`, plus the two view fixes found while dogfooding (see SC-007 below), which are covered by `tests/usage.lua`. Neovim 0.12.2, macOS. `tests/offline.sh` exits 0 with network access denied.

| Suite | Result |
| --- | --- |
| `tests/observer.lua` | 30 passed (29 existing, plus 1 new: V16) |
| `tests/reader.lua` | 55 passed (54 existing, plus 1 new: V1, V7, R4) |
| `tests/agents.lua` | 26 passed (unchanged) |
| `tests/workspaces.lua` | 20 passed (unchanged) |
| `tests/inbox.lua` | 11 passed (unchanged) |
| `tests/waiting.lua` | 14 passed (13 existing, plus 1 new: V6) |
| `tests/usage.lua` (new) | 21 passed |
| `tests/release.sh` | all checks ok |

No existing assertion was changed or removed (SC-006). The diff of the three extended suites adds cases only.

## Requirements

| ID | Check | Result |
| --- | --- | --- |
| FR-001 | `usage.lua` V1–V5, cancel, judge kind; `reader.lua` 013 case (brief, word, passage); `waiting.lua` 013 V6 (judge). One record per call that started a process. | Pass |
| FR-002 | `usage.lua` round trip: the exact line is `{v,t,project,kind,outcome,in,out,cr,cw}`. V1 checks the whole record. | Pass |
| FR-003 | `usage.lua` V10: strings planted in the prompt, an artifact path, the reply fields, the usage object, stderr and the wrapper error text; 4 kinds × 5 modes; none appear in the usage folder. | Pass |
| FR-004 | `usage.lua` V9 (`-1`, `"12"`, `1.5`, `null`, `1e16`, `[]`, a string, absent: unknown), V3, V14 (invalid counts on read are unknown). | Pass |
| FR-005 | `usage.lua` V1 (wrapper with all four counts, plus the `iterations` and `cache_creation` keys, which are ignored) and V5 (`is_error` wrapper keeps its counts). Live key names confirmed at planning (research R2). | Pass |
| FR-006 | `usage.lua` V2 and the judge-kind case (bare results with `usage` validate; `usage` is not in the result). V3: a provider with no usage works as before. Documented in `contracts/provider-usage.md` and the README. | Pass |
| FR-007 | `usage.lua` "FR-007": `append` raising or returning false leaves the result and the error unchanged. V8: error text unchanged. The existing provider failure tests in `reader.lua` pass unmodified. | Pass |
| FR-008 | `usage.lua` V11 (three periods, kind and project tables, outcomes, four token totals, unknown) and "View" (`:SpecForgeUsage`, `r`, `q`); `observer.lua` V16 (`U` on the dashboard). | Pass |
| FR-009 | `usage.lua` V11 (`unknown: N calls` on each tokens line, and an `unknown` column) and V3; header `… with unknown tokens` in V11 and V16. | Pass |
| FR-010 | `observer.lua` V16: `none`, then `1 · in 1,234 · out 3`, then `2 · in — · out — · 2 with unknown tokens`, then the seeded Today figures. | Pass |
| FR-011 | The records are stored only under `stdpath('state')/specforge/usage`, folder 0700 and file 0600 (round trip). The module has no network code. All suites pass under the network-deny profile. | Pass |
| FR-012 | `usage.lua` V15: `C` with `clear` deletes the file. `nope`, Escape (nil), `Clear` and `clear ` keep it byte-identical. | Pass |
| FR-013 | `usage.lua` V13: two headless Neovim processes append 500 records each at once, giving 1,000 records and 0 unreadable. | Pass |
| FR-014 | `usage.lua` V11: the view's first line. The judge, brief and explanations are the only callers of `provider.run`. Herdr agents are never read. | Pass |
| FR-015 | `usage.lua` V11: a record at 23:59:59 the day before is in the last 7 days but not in Today (G1). 00:00:00 six days back is the first second of the last 7 days. 23:59:59 seven days back counts in all time only. | Pass |
| FR-016 | VISION.md lists 013, and Evidence Hooks & Completion Gate is now 014 (V18). | Pass |

## Success criteria

| ID | Check | Result |
| --- | --- | --- |
| SC-001 | V1–V5, cancel, V8 and V6 cover each kind and each outcome. The counts match the fake provider's `usage` exactly. | Pass |
| SC-002 | V10 | Pass |
| SC-003 | V3, V11 (a judge group with no cache counts shows `—`, not `0`), the header with two calls and no usage (`usage.lua` and V16) | Pass |
| SC-004 | V11: 8 records over 11 days, 3 projects (two named `specforge`, shown with their full paths) and no project, every kind and outcome, compared with hand-written figures. The header equals Today (V11 and V16). | Pass |
| SC-005 | V12: 73,000 records; `usage.open()` with an empty cache took 160–175 ms across runs. | Pass |
| SC-006 | Every existing suite passes with its expectations unmodified. | Pass |
| SC-007 | Dogfooding with the claude preset (T026), 2026-12-14; see below | Pass |

## Dogfooding (SC-007, T026)

On 2026-12-14 the maintainer used SpecForge with the claude preset (claude 2.1.346) for one session. A PATH wrapper logged each call's raw stdout next to the usage store. The session made 8 calls: 2 briefs, 2 word explanations and 3 passage explanations in `gazdapek`, and 1 judge call in `show` mode in `specforge`.

- **Figures:** all 7 calls that finished recorded exactly the four counts in claude's own `usage` (for example, the judge call: in 2, out 566, cache read 1,191, cache write 3,963). The passage cancelled by closing its window was recorded as `cancelled` with no counts, and the view shows it as unknown, not 0.
- **Header:** the maintainer confirmed that the dashboard header matched the view's Today section (`7 · in 12 · out 3,981 · 1 with unknown tokens` before the judge call) and updated without a refresh.
- **Fixed while dogfooding:** the view said "unknown: 1 calls", and the column headings of the "by kind" and "by project" tables were left-aligned over right-aligned numbers. Both are fixed: singular "call", and right-aligned headings.

## Notes for the maintainer

- **G2 (analysis):** each call now writes one usage record and decodes stdout once more. This adds well under a millisecond per call, measured against nothing; it was not benchmarked.
- **Where the view opens:** the usage view opens in a split below the current window, as the audit view does. It does not replace the current window's buffer, so the dashboard stays visible. This is how T013's phrase "like the audit view" was read.
- **The judge path:** V6 drives a real judged turn in `show` mode through the inbox, `policy`, `judges/ai` and `provider.run`. The background watcher, which runs with the dashboard closed, uses the same `policy.judge_turn` → `provider.run` path. It was not exercised separately here.
- **Cancellation on exit:** a call cancelled by `VimLeavePre` (`kill_all`) writes its record in a scheduled callback, which may not run before Neovim exits. The spec accepts this loss.
- **`reader.lua` already sets `handle.started`** (to `uv.hrtime()`). For that reason the provider keeps the record's start time and project in locals, not in handle fields. If they were handle fields, the reader would overwrite the start time.
- **`main_of`** in `reader.lua` calls `layout.load()` on each request. This also refreshes the layout module's "last written" marker to match the file on disk. At worst, the dashboard's next `layout.update` skips or repeats a write of identical content.

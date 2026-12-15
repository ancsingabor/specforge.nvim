# Verification: SpecForge's Internal Token Counter (013)

**Status:** accepted by the maintainer on 2026-12-15, after Review 1 and Review 2. Not yet merged.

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

## Independent Review 1

**Reviewer:** an independent agent with no part in writing the slice, judging only against the 013 documents, the constitution and the code. It ran headless with HOME and every XDG folder pointed at scratch folders, HERDR_* and HC_* unset, and no network. It did not run the real `claude` CLI, any model provider, `herdr`, `herdr-app` or `hc`, and left the repository unchanged. Its probes covered day boundaries and DST in four time zones (including Santiago and Lord Howe), a year of records, full calls through a fake provider with planted secrets, and several Neovim processes writing at once.

**State reviewed:** `803b833`, clean tree. `tests/offline.sh` exited 0 with the deny profile active: observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 14, usage 21; `release.sh` 44 checks ok.

**Verdict:** pass, no blockers. FR-001–FR-016 and SC-001–SC-006 pass; SC-007 was accepted from the dogfooding record above. SC-005 re-measured: 73,000 records first open in 191 ms with an empty cache, 22 ms with it filled.

**Limitations:**
- **L1:** the first write can lose a record when several Neovim processes create the store at the same moment. `M.file()` checks the folder and then calls `vim.fn.mkdir`; the second process gets `E739 … file already exists`, and `append` returns false. 2 of 8,000 records were lost in a 4-process stress test, only at store creation. The call itself is not affected. Suggested fix: treat "already exists" as success.
- **L2:** a judge call is recorded as "no project" when the agent's main checkout is unknown (a registered folder that is not a git repository, or `read_repo` failing). `policy.build_input` sets `project = it.main`, where elsewhere policy uses `it.main or it.project`. Suggested fix: `it.main or it.project`, as the reader already falls back.

**Notes:**
- **N1:** the dashboard header recomputes all three periods' totals on every redraw, about 18 ms with a year of records. No requirement covers this.
- **N2:** "with unknown tokens" counts a call when any of its four counts is unknown, so a provider that reports only input and output shows complete in/out figures alongside "1 with unknown tokens". Conservative, as data-model.md defines it.
- **N3:** the README says records never hold paths, but the project's main checkout path is stored (FR-002, R4). Suggested wording: "no artifact file paths (only the project folder)".
- **N4:** the kind and project tables show total calls, not calls by outcome; outcomes appear on each period's calls line. Matches `contracts/usage-view.md`.
- **N5:** two contrived, untested edge cases: a store truncated in place by an outside tool (same inode) that grows past the old read offset before the next read; and a call cancelled at Neovim exit (already noted above, accepted by the spec).

**Fixes after Review 1** (2026-12-14, at the maintainer's go-ahead: L1, L2 and N3 fixed; N1, N2, N4 and N5 accepted as recorded):
- **L1:** `usage.file()` creates the folder inside `pcall` and treats a failure as success when the folder exists afterwards. Regression test "Review 1 L1" in `tests/usage.lua` makes `mkdir` create the folder and then fail with E739, as the losing process sees it, and asserts the record is written.
- **L2:** `policy.build_input` sets `project = it.main or it.project`. Regression test "Review 1 L2" asserts the fallback without a main checkout and that the main checkout is still preferred.
- **N3:** the README now says records hold no file paths "(only the project folder)".
- Both regression tests fail on `803b833` and pass with the fixes. `tests/offline.sh` exits 0 with the deny profile active: observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 14, usage 23; `release.sh` 44 checks ok.

## Independent Review 2

**Reviewer:** a second independent agent with no part in writing the slice or its fixes, confirming only (Constitution VI). Same isolation as Review 1: HOME, every XDG folder and TMPDIR in scratch folders, HERDR_* unset, no network, no model provider, repository unchanged.

**State reviewed:** `e3e1ea4`, clean tree. `tests/offline.sh` exited 0 with the deny profile active: observer 30, reader 55, agents 26, workspaces 20, inbox 11, waiting 14, usage 23; `release.sh` 44 checks ok.

- **L1:** fixed, with a regression test. A real `mkdir` failure (state folder under a regular file) still returns `false` with the error.
- **L2:** fixed, with a regression test. The project stays out of the judge prompt.
- **N3:** fixed (wording).
- **Fail before, pass after:** `tests/usage.lua` on scratch copies of `e3e1ea4`: fixed tree 23/0; both files from `803b833` 21/2 (L1, L2); only `usage.lua` from `803b833` 22/1 (L1); only `policy.lua` from `803b833` 22/1 (L2).
- **Problems caused by a fix:** none.

**Verdict:** ready for the maintainer's decision.

## Decision

Accepted by the maintainer on 2026-12-15, after Review 1 (`803b833`, pass, no blockers; L1, L2 and N3 fixed in `e3e1ea4`) and Review 2 (`e3e1ea4`, ready for decision). Accepted as recorded: N1 (header recomputes all totals on each redraw), N2 (any unknown count marks the call), N4 (tables show total calls, not by outcome) and N5 (outside in-place truncation; calls cancelled at exit).

Next: merge to main.

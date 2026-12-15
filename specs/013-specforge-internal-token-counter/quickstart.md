# Validation guide: SpecForge's Internal Token Counter

## Prerequisites

- Neovim 0.12.2 and macOS, as for 001–012.
- The suites run headless, offline, with their own `XDG_STATE_HOME`, and use only `tests/fixtures/fake_provider.sh`.

```sh
tests/offline.sh                              # every suite, network denied
nvim --headless --clean -l tests/usage.lua    # this slice's suite alone
```

## Scenarios

| # | Checks | Setup | Expected |
| --- | --- | --- | --- |
| V1 | US1-1, FR-005 | Fake provider `wrapped` with `SPECFORGE_FAKE_USAGE` holding all four counts; request a brief | One record: `kind: brief`, `outcome: succeeded`, the four counts, the main checkout as project |
| V2 | US1-2, FR-006 | Bare `reply` with `usage` (input and output only); word explanation | The explanation validates as before; the record has `in`/`out`, with `cr`/`cw` absent |
| V3 | US1-3, FR-004 | Bare `reply` without `usage`; passage explanation | Record `succeeded`, no counts; the view shows `unknown: 1 calls` and no zero |
| V4 | US1-4 | `sleep` past `provider_timeout_ms` | Record `timed out`, no counts |
| V5 | US1-5 | `wrapped_error` with usage; then `fail`; then `garbage` | Three `failed` records; the first has its counts, the others none |
| V6 | US1-6 | Judge in `show` mode, from the waiting suite; then a judge timeout shorter than the provider's | Records `kind: judge` with the agent's main checkout; the second is `timed out` |
| V7 | US1-7 | Show a saved brief again | No new record |
| V8 | Edge case | `provider = { '/nonexistent' }` | No record; the error message is unchanged |
| V9 | Edge case | Malformed usage: `-1`, `"12"`, `1.5`, `usage: []` | Those counts unknown; the result is still accepted |
| V10 | SC-002, FR-003 | Plant distinct strings in the prompt (artifact text), the model output and stderr; run every kind | `grep` of the usage folder finds none of them |
| V11 | US2, SC-004 | Seed records over 8+ days, 3 projects (two with the same name), every kind and outcome | Every figure in the view and the header equals a hand count kept in the test |
| V12 | SC-005 | Seed 73,000 records; open the view with an empty cache | Opens in under 1 s |
| V13 | FR-013 | Two headless Neovim processes append 500 records each at once | 1,000 readable records, none unreadable |
| V14 | Edge case | Append a truncated line and a non-JSON line | The view counts them as unreadable; the other figures are unchanged |
| V15 | US4 | `C`, then type `clear`; then repeat with `nope` | The file is gone and the view shows none; then nothing changes |
| V16 | US3-3 | Dashboard open; a call ends | The header updates without a manual refresh |
| V17 | SC-006 | Run the existing suites | Their expectations pass unmodified |
| V18 | FR-016 | Read VISION.md | 013 is listed; Evidence Hooks is 014 |

## Live check (done at planning, 2026-12-14)

One minimal call through the claude preset's arguments confirmed the four `usage` keys ([research R2](research.md#r2--reading-usage-from-provider-output)). Repeat it only if a later `claude` version changes its JSON output.

## Dogfooding (SC-007)

Use SpecForge for one working session with the claude preset: at least one brief, a few explanations, and the judge in `show` mode. Then compare the view's figures for a call with that call's own `usage` output, and confirm the header matches "Today". The maintainer then accepts or rejects the slice.

# Implementation Plan: SpecForge's Internal Token Counter

**Feature** 013-specforge-internal-token-counter · **Date** 2026-12-14 · [Specification](spec.md)

## Summary

All four of SpecForge's own model calls (brief, word explanation, passage explanation, judge) already go through one function, `provider.run`. This slice records each call there, when it ends:

- **Recording (US1):** `provider.run` takes an optional project for the call. Once the provider process has started, the call's end writes one usage record to a local JSON Lines file. A call that never started writes nothing. The record holds the start time, the project, the kind, the outcome and four token counts. Each count is a number or unknown (R1–R4).
- **Reading usage (R2):** counts are taken from a `usage` object in the provider's output. This is the object the claude preset's JSON output already carries, and any other command may print one. Usage is read even when the call failed. A missing or invalid count is unknown, never zero.
- **Usage view (US2):** `:SpecForgeUsage`, or `U` on the dashboard, opens `specforge://usage`. It shows today, the last 7 days and all time, each with totals, a per-kind table and a per-project table. Next to any token total, it shows how many calls had unknown tokens (R6).
- **Header (US3):** one line in the dashboard header with today's calls, input and output tokens, and the number of unknown calls (R7).
- **Clear (US4):** `C` in the usage view, after a typed confirmation, deletes the usage file (R8).
- **VISION.md:** adds 013 and renumbers Evidence Hooks to 014 (FR-016).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2. Bundled APIs only. No new dependency. |
| Modules changed | `provider.lua` (usage parsing, the record at the end of a call, an optional `meta` argument and cancel reason), `reader.lua` and `judges/ai.lua` (pass the project), `policy.lua` (the judge's own timeout cancels as "timed out"), `dashboard.lua` (header line, `U` key, legend), `plugin/specforge.lua` (`:SpecForgeUsage`). |
| New module | `usage.lua`: append a record, read the file incrementally, aggregate, and render the view. One module, because FR-001–FR-015 all concern the same file. |
| Model provider | The existing contract, plus an optional `usage` output field. See the [provider usage contract](contracts/provider-usage.md). |
| Storage | `stdpath('state')/specforge/usage/v1.jsonl`: one line per call, appended with `O_APPEND` (folder 0700, file 0600). See the [data model](data-model.md). |
| Validation | A new `tests/usage.lua` suite, extensions to `tests/reader.lua` and `tests/waiting.lua`, the fake provider's new usage modes, the offline runner, and dogfooding (SC-007). See the [validation guide](quickstart.md). |
| Performance | The file is read incrementally from the last offset, so only new lines are decoded. With a year at 200 calls a day (73,000 lines, about 8 MB), the first read stays under 1 s (SC-005, R5). |
| Scale | One user and one machine. Several Neovim instances may append at once (FR-013). |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Not affected. No derived text. | Records contain no artifact text (FR-003). |
| II — local-first | Pass | Records stay in local state and are never sent anywhere (FR-011). No new network use. |
| III — deterministic coordination | Not affected | Recording does not change any call's result, error or timing (FR-007). A write failure is logged to the debug log and otherwise ignored. |
| IV — bounded autonomy | Pass. The counter observes and never blocks (no budgets). | No new actions. Clearing deletes only SpecForge's own usage file, after a typed confirmation. |
| V — isolation and security | Pass. Provider output is untrusted. | Usage numbers are validated (whole numbers from 0 to 2^53). No prompt, output or error text is kept. Tests use isolated state (`XDG_STATE_HOME`) and the fake provider only. |
| VI — evidence-based completion | Pass. Nothing here is best-effort: parsing and counting are deterministic. | Each FR and SC maps to a check in the [validation guide](quickstart.md). Two reviews at most. |
| VII — replaceable integrations | Pass. Usage is optional for every provider. | One generic `usage` field, whose names match the claude preset's wrapper, so the preset needs no special code. The field names were confirmed live against the installed `claude` 2.1.346 on 2026-12-14 (R2). |
| VIII — incremental delivery | Pass | One new module and small hooks in existing ones. Dogfooded on SpecForge itself. |

There are no violations, so Complexity Tracking is omitted.

**New abstractions, justified (VII):**
- The `usage.lua` module: FR-001, FR-008, FR-010 and FR-012 need one owner for the usage file.
- The optional `meta` argument of `provider.run`: the project (FR-002) is known only to the caller.

## Project Structure

### Documentation (this feature)

```text
specs/013-specforge-internal-token-counter/
├── spec.md
├── plan.md              # this file
├── research.md          # R1–R9
├── data-model.md        # usage record, totals
├── quickstart.md        # validation guide
├── contracts/
│   ├── provider-usage.md  # optional usage field, recording at the end of a call
│   └── usage-view.md      # :SpecForgeUsage, U, header line, clear
├── checklists/requirements.md
└── tasks.md             # /speckit-tasks
```

### Source Code (repository root)

```text
lua/specforge/
├── usage.lua            # NEW: record, incremental read, totals, view, clear
├── provider.lua         # usage parsing; record at the end of run(); meta; cancel reason
├── reader.lua           # pass { project = main checkout } to run()
├── judges/ai.lua        # pass the judge input's project to run()
├── policy.lua           # judge timeout cancels the handle as 'timed out'
└── dashboard.lua        # header line, U key, legend entry
plugin/specforge.lua     # :SpecForgeUsage
tests/
├── usage.lua            # NEW suite (US1–US4, SC-001–SC-005)
├── reader.lua           # brief/word/passage records via the fake provider
├── waiting.lua          # judge records, judge timeout as 'timed out'
├── offline.sh           # runs tests/usage.lua
└── fixtures/fake_provider.sh  # SPECFORGE_FAKE_USAGE: usage in the wrapper, bare result or error
VISION.md                # 013 added, Evidence Hooks → 014
README.md                # the usage view, and the optional usage field for custom providers
```

**Structure Decision:** a single Neovim plugin, as in 001–012. There is one new module, and everything else is small hooks in existing modules.

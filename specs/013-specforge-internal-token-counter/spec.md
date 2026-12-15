# Feature Specification: SpecForge's Internal Token Counter

**Feature Branch**: `013-specforge-internal-token-counter`

**Created**: 2026-12-14

**Status**: Draft

**Input**: User description: "SpecForge's internal token counter. SpecForge makes its own model calls through the configured provider command: the file brief (003), word and passage explanations (002, 009) and the AI judge for waiting agents (007). Today the developer cannot see what these calls cost. Count the tokens SpecForge itself uses, separately from the coding agents it observes. For every provider call, record when it ran, which project, which kind of call (brief, word explanation, passage explanation, judge), whether it succeeded, timed out or failed, and the input, output and cached token counts when the provider reports them. A provider that reports no usage is counted as a call with unknown tokens, never as zero, and nothing is estimated silently. The developer can see totals in Neovim for today, the last 7 days and all time, broken down by kind of call and by project. A short summary also appears in the dashboard header. Usage records stay local and private: no prompt text, artifact text or model output is stored, only counts and metadata, and the developer can clear them. The core stays tool-agnostic: the claude preset reports usage from its JSON output, any other command may report it in an optional field, and none is required. Out of scope: tokens used by coding agents in Herdr, prices or currency, budgets and limits that block calls."

## Context

SpecForge calls a model itself in four places, all through the one configured provider command (`claude` preset or any local command):

- **Brief** (003): the whole-file brief.
- **Word explanation** (002): K on a word.
- **Passage explanation** (009): K on a 2–5 sentence highlight.
- **Judge** (007): the AI judge reading a finished agent turn. It can run in the background while the dashboard is closed (the watcher).

Saved briefs and explanations are reused without a new call; only calls that actually run the provider cost tokens. The coding agents in Herdr are separate programs with their own usage, and this slice does not count them.

## Clarifications

### Session 2026-12-14

- Q: When the provider reports tokens written to its cache separately from tokens read from it, how should SpecForge count them? → A: As a fourth count: input, output, cache read and cache write; "cached" means cache read.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Every SpecForge model call is recorded (Priority: P1)

Whenever SpecForge runs the provider, it writes one usage record: when, which project, which kind of call, the outcome, and the token counts the provider reported, or "unknown" where it reported none. Nothing from the prompt, the artifact or the answer is kept.

**Why this priority**: Without the records there is nothing to show. On its own it already lets the developer (or a test) inspect what SpecForge spent.

**Independent Test**: With a stub provider that prints known usage, trigger one call of each kind and one timeout, one failure and one call with no usage; check that exactly one record per call exists with the right fields, and that no prompt, artifact or output text appears in the stored records.

**Acceptance Scenarios**:

1. **Given** the claude preset, **When** a brief is generated, **Then** one record is written with kind "brief", the project, outcome "succeeded" and the input, output, cache-read and cache-write token counts from the provider's JSON output.
2. **Given** a custom provider command whose output includes the optional usage field, **When** a word explanation runs, **Then** the record carries the counts from that field.
3. **Given** a custom provider command that reports no usage, **When** a passage explanation runs, **Then** the record has outcome "succeeded" and tokens "unknown" (not zero).
4. **Given** a call that exceeds the provider timeout, **When** it is stopped, **Then** a record with outcome "timed out" and unknown tokens is written.
5. **Given** a provider that exits with an error or prints an invalid result, **When** the call ends, **Then** a record with outcome "failed" is written, with any token counts the provider still reported.
6. **Given** the judge runs from the background watcher while the dashboard is closed, **When** its call ends, **Then** it is recorded with kind "judge" and the agent's project, as any other call.
7. **Given** a saved brief or explanation is shown again, **When** no provider runs, **Then** no record is written.

---

### User Story 2 - See the totals in Neovim (Priority: P1)

The developer opens a usage view and sees, for today, the last 7 days and all time: the number of calls, the input, output, cache-read and cache-write tokens, and how many calls had unknown tokens; broken down by kind of call and by project.

**Why this priority**: This is the value the developer asked for: knowing what SpecForge's own calls cost.

**Independent Test**: Seed records spread over several days, kinds, projects and outcomes (including unknown usage); open the view and compare every figure with a hand count.

**Acceptance Scenarios**:

1. **Given** records exist, **When** the developer opens the usage view (by command, or by a key from the dashboard), **Then** it shows the three periods, each with totals, a per-kind breakdown and a per-project breakdown.
2. **Given** some calls in a period have unknown tokens, **When** the totals are shown, **Then** the token figures are marked as covering only the calls that reported usage, and the number of calls with unknown tokens is shown next to them.
3. **Given** calls that timed out or failed, **When** the view is shown, **Then** call counts show how many succeeded, timed out, failed or were cancelled.
4. **Given** no records exist, **When** the view opens, **Then** it says no SpecForge model calls have been recorded yet.
5. **Given** a call was made for a file outside any registered project, **When** the per-project breakdown is shown, **Then** it appears under "no project".

---

### User Story 3 - Short summary in the dashboard header (Priority: P2)

The dashboard header shows one short line for today: SpecForge's calls and tokens, and how many had unknown tokens, if any.

**Why this priority**: Keeps usage visible without opening another view; depends on Story 1 only.

**Independent Test**: Seed today's records and open the dashboard; the header line matches today's totals in the usage view. With no calls today, the line shows zero calls and no token figure is invented.

**Acceptance Scenarios**:

1. **Given** calls were recorded today, **When** the dashboard is shown, **Then** its header shows today's call count and today's input and output tokens.
2. **Given** some of today's calls have unknown tokens, **When** the header is shown, **Then** it says how many, so the token figure is not read as complete.
3. **Given** a call ends while the dashboard is open, **When** the dashboard next refreshes, **Then** the header reflects it.

---

### User Story 4 - Clear the records (Priority: P3)

The developer can delete all usage records from Neovim, after a confirmation.

**Why this priority**: Privacy control the description requires; small and independent.

**Independent Test**: Seed records, clear them with confirmation, check the view and header show no usage and the stored records are gone; cancel the confirmation and check nothing changed.

**Acceptance Scenarios**:

1. **Given** records exist, **When** the developer asks to clear them and confirms, **Then** all records are deleted and the view and header show no usage.
2. **Given** the confirmation is shown, **When** the developer declines, **Then** nothing is deleted.

---

### Edge Cases

- The provider reports some counts but not others (for example input and output, no cache counts): the reported ones are kept, the missing ones are unknown for that call.
- The usage field is malformed (negative, not a number, wrong shape): those counts are unknown; the call's result is still accepted or rejected exactly as today, and usage never makes a good result fail.
- The provider command cannot be started at all (not configured, not found): no model ran, so no record is written; the existing error message is unchanged.
- A call is cancelled (window closed, Neovim quits) after the provider started: it is recorded as "cancelled" with unknown tokens if it can still be written; a record lost because Neovim exited is acceptable.
- Several Neovim instances make calls at the same time: no record is lost or corrupted.
- The record store is missing, unreadable or partly corrupt: the view shows what it can read and says some records could not be read; provider calls keep working and are never blocked by the counter.
- A call starts before midnight and ends after: it counts on the day it started.
- A project is later removed from SpecForge: its records stay and keep its name until cleared.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Every provider call SpecForge starts (brief, word explanation, passage explanation, judge) MUST produce exactly one usage record when it ends, whatever its outcome.
- **FR-002**: A usage record MUST contain only: the start time, the project (or "no project"), the kind of call, the outcome (succeeded, timed out, failed, cancelled), and the input, output, cache-read and cache-write token counts, each either a reported whole number or unknown.
- **FR-003**: A usage record MUST NOT contain prompt text, artifact text, file paths of artifacts, model output, error text from the provider, or secrets.
- **FR-004**: A count the provider did not report, or reported in an invalid form, MUST be stored as unknown, never as zero, and MUST NOT be estimated.
- **FR-005**: For the claude preset, SpecForge MUST read the counts from the usage information in its JSON output, including on calls whose output reports an error.
- **FR-006**: Any other provider command MAY report usage in an optional, documented field of its output. A provider that omits it MUST keep working exactly as today. The provider contract MUST document the field.
- **FR-007**: Recording usage MUST NOT change any call's result, error message or timing as seen by the developer, and a failure to record MUST NOT make a call fail.
- **FR-008**: The developer MUST be able to open a usage view in Neovim, by a command and from the dashboard, showing for today, the last 7 days (today and the 6 days before) and all time: call counts by outcome, input, output, cache-read and cache-write token totals, and the number of calls with unknown tokens; broken down by kind of call and by project.
- **FR-009**: Wherever a token total covers calls with unknown usage, the view and header MUST show the number of such calls next to the total, so the total is never presented as complete when it is not.
- **FR-010**: The dashboard header MUST show a one-line summary of today: number of calls, input and output tokens, and the number of calls with unknown tokens when there are any.
- **FR-011**: Usage records MUST be stored only on the developer's machine, in SpecForge's local state, and MUST never be sent anywhere.
- **FR-012**: The developer MUST be able to delete all usage records from Neovim after an explicit confirmation.
- **FR-013**: Concurrent calls, including from several Neovim instances, MUST NOT lose or corrupt each other's records.
- **FR-014**: Usage of coding agents running in Herdr MUST NOT be counted or mixed into these totals; the view MUST say that it covers SpecForge's own calls only.
- **FR-015**: Days MUST be counted in the developer's local time, by when the call started.
- **FR-016**: VISION.md MUST list this slice as 013 in its delivery sequence and renumber Evidence Hooks & Completion Gate to 014.

### Key Entities

- **Usage record**: one provider call: start time, project, kind, outcome, input/output/cache-read/cache-write token counts (each a number or unknown). No text from the call.
- **Call kind**: brief, word explanation, passage explanation, judge.
- **Outcome**: succeeded, timed out, failed, cancelled.
- **Usage totals**: computed per period (today, last 7 days, all time), per kind and per project: calls by outcome, known token sums, and calls with unknown tokens.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In a test run with one call of each kind and each outcome, 100% of calls have exactly one record, and every reported count matches the provider's output.
- **SC-002**: No stored record contains any text from a prompt, artifact or model output (checked by searching the store for distinctive strings planted in the test prompt, artifact and output).
- **SC-003**: A call whose provider reports no usage is never shown as zero tokens anywhere: 0 of such calls contribute a zero count, and every total covering them shows the unknown-call count.
- **SC-004**: Every figure in the usage view and the header matches a hand count over a seeded set of records spanning at least 8 days, 3 projects, all kinds and all outcomes.
- **SC-005**: The usage view opens in under 1 second with a year of records at 200 calls a day.
- **SC-006**: Existing provider behaviour is unchanged: the existing provider, reader and judge test suites pass without modification of their expectations.
- **SC-007**: The maintainer uses SpecForge with the counter for one working session (dogfooding), compares the claude preset's figures with what the provider reported, and accepts it.

## Assumptions

- "Cached" means cache read: input tokens the provider reports as served from its cache. Tokens written to the cache are a separate cache-write count, never merged into input or cache read. A provider that reports a single cached figure fills cache read; its cache write is unknown.
- The claude preset's JSON output already includes a usage object; planning confirms the field names against the installed `claude` version (Constitution VII).
- The project of a brief or explanation is the registered project that contains the file; of a judge call, the project of the agent's feature. Otherwise "no project".
- Records are kept until the developer clears them; there is no automatic expiry. Record size is small enough that this needs no limit in this slice.
- Clearing deletes all records at once; per-project or per-period clearing is not needed now.
- Records live under SpecForge's existing local state folder, outside any repository, so the 011 release check is unaffected.
- No new dependency is needed.

## Out of Scope

- Tokens used by coding agents in Herdr (TUI or app).
- Prices, currency or cost estimates.
- Budgets, limits or warnings that block or delay calls.
- Estimating tokens for providers that do not report them.
- Per-model or per-provider breakdowns.
- Exporting records.

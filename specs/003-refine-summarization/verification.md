# Verification — Feature 003 (File Brief)

## Implementer record (T020)

| Item | Value |
| --- | --- |
| Date | 2026-11-29 |
| Tested commit | `03a3b62`, from a fresh clone with a clean working tree |
| Environment | macOS, NVIM v0.12.2, Claude Code 2.1.332 |
| `tests/offline.sh` (runs both `tests/observer.lua` and `tests/reader.lua` under a network-deny sandbox) | profile active; observer 29 passed, 0 failed; reader 45 passed, 0 failed |

### Deviations and decisions made during implementation

- **Unstable JSON key order.** T008/T019 ask for old `summaries` to survive a brief save "byte-for-byte as JSON". `vim.json.encode` does not keep a stable key order, so a byte comparison failed even though the data was identical. The test compares the decoded structures instead.
- **Unit across a sentence end (bug found by dogfooding).** `text.numbers` took the first word of the next sentence as a unit, so "Neovim 0.12.2. Time limits…" read as `0.12.2 time` and raised a false `number_not_in_source`. Fixed: a unit never follows sentence punctuation, and the brief check reads each brief item on its own. A regression test was added.
- **Length overshoot (seen in dogfooding, predicted by research).** The first real run gave 298, 312, 325 and 316 words, so three of four briefs were `too_long`. The prompt now adds a budget: `what_it_is` ≤ 45 words, each item one sentence of ≤ 22 words. The contract's "about 240, never more than 300" wording is unchanged. Re-run: 182–206 words, all `checked`.
- **Failure messages for explanations** follow the same classification (provider contract). For example, the Feature 002 text "Provider unavailable: cannot start …" is now `provider not found: <command>`.
- **Dead code removed with the section summary.** `store.get_summary` and `put_summary` are gone; old `summaries` are still parsed and kept.
- **Jump target for an ID.** A jump goes to the line where the ID is defined (`**FR-001**` or a heading) before falling back to its first mention, so it does not land in the Clarifications section.

## Dogfooding (T021): automated measurements

Real `claude` preset, called directly via `provider.run` with the reader's prompt, outline, resolution and check (headless, not through the key press). Timings are request → result.

| File | Time (SC-005, ≤ 60 s) | Words (≤ 300) | Decisions | Open items | Unresolved refs | Check |
| --- | --- | --- | --- | --- | --- | --- |
| `specs/001-project-workflow-observer/spec.md` | 11.1 s | 204 | 7 | 2 | 0 | checked |
| `specs/001-project-workflow-observer/plan.md` | 7.5 s | 182 | 7 | 1 | 0 | checked |
| `specs/002-semantic-spec-reader/spec.md` | 11.1 s | 206 | 7 | 1 | 0 | checked |
| `specs/002-semantic-spec-reader/plan.md` | 10.1 s | 195 | 7 | 2 | 0 | checked |

All references resolved to an ID in the file or to a section token. Jumping by key press on these four briefs is still part of the maintainer's walk-through below.

### Still to do by the maintainer (T021 rest, T017)

- [x] In Neovim, press `gs` on each of the four files and follow the references (SC-001, SC-005). Done by the maintainer on 2026-11-29; key-press timings were not recorded.
- [x] SC-004: the maintainer read the four briefs on 2026-11-29 and judged them "perfect": each (a) conveys the main point, (b) has the key decisions they would pick, and (c) states nothing false. No findings.
- [x] SC-007: on 2026-11-29 the maintainer looked up at least 20 words with `K` and judged the Hungarian explanations correct. No findings. Agreed limit for a new explanation (SC-005 carry-over): **10 s**. Not timed with a clock: by the maintainer's judgment, new explanations came in under 10 s and were never annoying.
- [x] T017: the maintainer decided on 2026-11-29 that the chapter summary (User Story 3, FR-010) is **not needed**: the file brief alone conveys each file's meaning (SC-004). No follow-up slice is planned.

### Briefs from the probe (for the SC-004 review)

#### `specs/001-project-workflow-observer/spec.md`
11.1 s · 204 words · 7 decisions · 2 open items · unresolved refs 0 · check checked 

```text
Brief · specs/001-project-workflow-observer/spec.md

What it is
  Specification for Feature 001, a Neovim dashboard that helps developers find their registered and discovered SpecForge-layout projects. It lists each project's features, artifacts and inferred phases, and opens the source files, all from one place.

Key decisions
  1. All observer operations MUST work offline without an LLM and leave repository contents unchanged; registrations persist across restarts. → FR-008, SC-004
  2. Discovery stays inside explicitly approved roots, including symlinks, searches at any depth, stops at each project, and never scans home by default. → FR-001, US1
  3. Projects are recognized by the SpecForge standard layout (Spec Kit 1.4.0) regardless of version; each worktree is a separate entry. → FR-002, Session 2026-11-28
  4. Phase shows the latest file observed; any other combination shows “Phase unknown” with a named reason, per the FR-004 table. → FR-004, Session 2026-11-28 (second round), Session 2026-11-28 (third round)
  5. Agent execution status always appears as unavailable; artifacts MUST never establish that an agent is running, blocked or finished. → FR-005
  6. The dashboard refreshes all registered projects once per opening, then only on request; discovering new projects is a separate action. → FR-006, Session 2026-11-28 (third round)
  7. Agent control, live events, translation, summaries, approvals, remote tests and implementation verification are deferred to later slices. → Assumptions

Open items
  • The oldest supported Neovim version is unspecified; acceptance testing only uses Neovim 0.12.2. → Session 2026-11-28 (second round), Assumptions
  • Time limits for discovery and manual refresh are not set yet; they must be measured on the developer’s Mac and agreed before acceptance. → Session 2026-11-28 (second round), SC-005
```

#### `specs/001-project-workflow-observer/plan.md`
7.5 s · 182 words · 7 decisions · 1 open items · unresolved refs 0 · check checked 

```text
Brief · specs/001-project-workflow-observer/plan.md

What it is
  This is the implementation plan for feature 001. It is a local Neovim plugin that discovers Spec Kit checkouts, lists them and their features in a read-only dashboard, and opens the original source files. It is for developers working in Neovim on macOS.

Key decisions
  1. The plugin is written in Lua for Neovim 0.12.2 on macOS and uses only bundled Neovim APIs. → Technical Context
  2. Discovery walks only a root the user explicitly selects and approves. → Summary, Constitution Check
  3. Registry entries live in Neovim's user state directory, outside checkouts, and observations are kept only in memory. → Technical Context, Constitution Check
  4. Refresh reads standard Spec Kit artifacts as data and publishes a separate observation for each feature. → Summary, Technical Context
  5. The plugin is read-only: no agent, remote execution, merge or deployment actions, and opening a file preserves its contents. → Constitution Check
  6. A single plugin is split into dashboard, registry and observer modules, and feature code loads only when the command is invoked. → Source code (proposed, repository root)
  7. Validation uses headless Neovim with disposable fixtures, then keyboard-driven dogfooding, with results mapped to FRs and SCs. → Technical Context, Constitution Check

Open items
  • Performance limits are not set yet; they are to be agreed and checked per SC-005 using timings measured on the developer's Mac. → Technical Context
```

#### `specs/002-semantic-spec-reader/spec.md`
11.1 s · 206 words · 7 decisions · 1 open items · unresolved refs 0 · check checked 

```text
Brief · specs/002-semantic-spec-reader/spec.md

What it is
  This spec defines Feature 002 for the Feature 001 dashboard. It is a reader that helps developers understand English specs and plans. It offers in-context word explanations in a helper language, short plain-English section summaries and a personal vocabulary list.

Key decisions
  1. The reader covers only each feature's spec, including recorded clarifications, and its plan; other artifacts stay source-only in this slice. → FR-001, Session 2026-11-28, Assumptions
  2. There is no translated view and no full rewrite; developers read the original, with word tooltips and section summaries on request. → FR-002, FR-003, Session 2026-11-28
  3. Text is generated only on an explicit key press through the developer's existing model provider, which receives only the needed section or selection. → FR-008, FR-009
  4. Derived text lives in SpecForge's local data outside the repository; the reader never writes to repositories or changes source files. → FR-005, FR-010
  5. Summaries MUST keep IDs, modal strength, numbers, exceptions and uncertainty, and an automatic check runs before a summary is shown as faithful. → FR-004, FR-006
  6. Saved results record their source text, are reused offline and are marked outdated when that text changes. → FR-008, FR-010
  7. The helper language is a single configuration value, Hungarian by default, and looked-up words appear in a vocabulary list across all projects. → FR-007, FR-012

Open items
  • No time limits are set yet for showing a new summary or explanation; they must be agreed during dogfooding before acceptance. → SC-006
```

#### `specs/002-semantic-spec-reader/plan.md`
10.1 s · 195 words · 7 decisions · 2 open items · unresolved refs 0 · check checked 

```text
Brief · specs/002-semantic-spec-reader/plan.md

What it is
  This implementation plan covers the Semantic Specification Reader, which extends the read-only spec and plan view from the Feature 001 Neovim plugin. Developers get word explanations in their helper language, section summaries and a vocabulary list.

Key decisions
  1. `K` explains a selected word in a tooltip, and `gs` summarizes the current section in a side window whose IDs jump to the source. → Summary
  2. Requests go on demand only to a configured local provider command, with a Claude Code preset as the default. → Summary, Technical Context
  3. The provider runs with no tools in an empty temporary directory, its returned text is never executed, and results must match a schema. → Constitution Check
  4. Requests are limited to the selection, the sentence and the section, and never include other files or configuration. → Technical Context, Constitution Check
  5. A local fidelity check covers IDs, modal words, numbers, exceptions, uncertainty and length before a summary is shown as faithful. → Summary, Constitution Check
  6. Results are saved as one JSON file per artifact under `stdpath('state')/specforge/reader/v1/` and marked outdated when the source changes. → Summary, Technical Context
  7. The plan uses Lua on Neovim 0.12.2 with bundled APIs only and no new dependency; `helper_language` defaults to `hu`. → Technical Context, Constitution Check

Open items
  • Response limits are not set yet; they will be measured and agreed during dogfooding. → Technical Context
  • The source code layout is labelled proposed, not final. → Source code (proposed, repository root)
```

## Independent Review 1 (T022)

By a separate agent session with no access to the implementer's reasoning, on 2026-11-29.

| Item | Value |
| --- | --- |
| Reviewed commit | `7c00d6f` (code from `03a3b62`), clean working tree |
| Runs | `tests/reader.lua` once: 45 passed, 0 failed. Real provider never called; probes used the fake provider and pure functions. |
| Probes | Seeded and borderline inputs to the check, resolution and classification; generation lifecycle (file edited, source window closed, source buffer wiped, malformed stored brief); the four recorded dogfood briefs re-checked at HEAD (all `checked`), and all 60 of their references followed (all land correctly). |

**Requirements.**
- Met: FR-001–FR-009, FR-011–FR-013 and SC-001–SC-003, SC-006, SC-008.
- Met by the recorded maintainer dogfooding: SC-004, SC-005 and SC-007.
- Not built, by maintainer decision (T017): FR-010.
- FR-004, FR-005 and FR-012 are met within the stated best-effort scope.

**Verdict: no blockers.**

### Findings and what was done

| ID | Class | Finding | Outcome |
| --- | --- | --- | --- |
| L1 | limitation | A brief whose file changed during generation was shown as current until the next `gs`. | **Fixed**: on a result the buffer is re-synced and compared; the brief shows `outdated`. Regression test "Review 1 L1/L5/N3/N4". |
| L2 | limitation | The protected-text check matches substrings and covers only backticks and double quotes (e.g. `` `sync` `` passes when the file has `` `sync.txt` ``; single-quoted labels are not checked). | **For approval** as a known limitation of the best-effort check (SC-004 review covers paraphrase). |
| L3 | limitation | IDs are only FR-, SC-, US and "User Story N"; other schemes (e.g. T999) are not checked, and a ref to an existing T005 is reported as `unknown_reference` (safe direction). | **For approval** as a known limitation. |
| L4 | limitation | Failure classification is plain phrase matching and can misname a reason (e.g. "req_401abc" → not logged in). | **For approval**; the original text is always shown after the reason. FR-013 now says the classification is best-effort. |
| L5 | limitation | A malformed stored brief (hand-edited or corrupted store) made `gs`/`gS` fail with a Lua error. | **Fixed**: the stored brief's shape is checked; a malformed one is ignored with "The saved brief was malformed and was ignored." and replaced by a new brief. Regression test. |
| N1 | note | Wiping the source buffer cancels a running brief (nothing saved); closing only the source window does not stop the spinner. | **Recorded** in `contracts/reader.md` as the intended behaviour. |
| N2 | note | Outdated footer says `checked against the earlier file`; the contract said `checked`. | **Contract updated** to the code's clearer wording. |
| N3 | note | A non-JSON reply did not quote the provider's output. | **Fixed**: the first 200 sanitized characters follow the reason. Regression test. |
| N4 | note | The prompt offered `S0` even when the outline has none (false alarm, safe direction). | **Fixed**: the prompt offers S0 only if the outline lists it. Regression test. |
| N5 | note | Numbers inside backticks or quotes in the source are not counted as source numbers, so a brief repeating them is flagged (false alarm, safe direction). | **For approval** as a known limitation. |

After the fixes: `tests/reader.lua` 46 passed, 0 failed.

## Independent Review 2 (T023)

By a separate agent session with no access to the implementer's reasoning, on 2026-11-29. Confirmation only, scoped to `git diff 7c00d6f 25f5571`.

| Item | Value |
| --- | --- |
| Reviewed commit | `25f5571`, clean working tree |
| Run | `tests/offline.sh` once: network-deny profile active; `tests/observer.lua` 29 passed, 0 failed; `tests/reader.lua` 46 passed, 0 failed. Real provider never called. |

| Finding | Fixed? | Regression test? | Verdict |
| --- | --- | --- | --- |
| L1: brief shown as current after the file changed during generation | Yes: result re-syncs and re-hashes the buffer, shows `outdated` on a mismatch | Yes ("Review 1 L1/L5/N3/N4") | Confirmed |
| L5: malformed stored brief caused a Lua error | Yes: `get_brief` checks the shape and returns `missing` with a note, which the reader shows | Yes | Confirmed |
| N3: non-JSON reply not quoted | Yes: the first 200 sanitized characters follow the reason | Yes | Confirmed |
| N4: prompt offered S0 without one in the outline | Yes: "S0 only if the outline lists it" | Yes | Confirmed |

The wording changes in `spec.md` (FR-013 best-effort) and `contracts/reader.md` (N1, N2) match the code. Problems caused by the fixes: none.

**Verdict: confirmed, no blockers.**

## Maintainer decision (T024)

**Accepted** by the maintainer on 2026-11-29, with these known limitations approved (constitution VI):

- **L2:** the protected-text check matches substrings and covers only backticks and double quotes.
- **L3:** only FR-, SC-, US and "User Story N" IDs are checked.
- **L4:** failure classification is best-effort phrase matching; the provider's own text is always shown.
- **N5:** a number that the source has only inside backticks or quotes is flagged when the brief repeats it (false alarm, safe direction).

The chapter summary (User Story 3, FR-010) is not needed (T017).

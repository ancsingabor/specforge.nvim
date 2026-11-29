# Feature Specification: Refine Summarization — File Brief

**Feature Branch**: `003-refine-summarization`

**Created**: 2026-11-29

**Status**: Clarified for planning

**Input**: User description: "Refine the summarization feature. We need a human-readable summary of the given file that takes 1–2 minutes to read. It should capture the main point in a readable form: what matters to the business, and the important technical and architectural decisions. We can try out examples during clarification. If we need more detail we will look in the file anyway, so the summary can contain references. Summarizing a few sentences under the cursor, as the current solution does, is not the best approach. Summarizing chapters (the content under Markdown headings) may be worth adding, but only if the main summary does not convey the meaning."

Builds on Feature 002 (Semantic Specification Reader). It also takes over the items that Feature 002's closing record moved to "the follow-up refinement feature": the whole-chapter summary question and the SC-003/SC-006 dogfooding evidence. The modal-flag questions become moot because the section summary is retired (see Assumptions).

## Clarifications

### Session 2026-11-29

- Q: Which files get a brief? → A: Each feature's spec and plan only, as in Feature 002. Other files stay source-only.
- Q: What happens to the cursor-based section summary (`gs`/`gS`)? → A: It is replaced. `gs` shows the file brief and `gS` regenerates it. The section summary is removed.
- Q: How do briefs fit constitution principle I? → A: Principle I is read as "keep exact what it mentions, never contradict the source, always surface open uncertainty". This is recorded as constitution amendment v1.2.0 (drafted as a patch, v1.1.1; raised to minor because it changes what selective derived text must keep).

### Session 2026-11-29 (example briefs)

- Q: Which format should a brief use? → A: Labelled parts: a "What it is" paragraph, numbered key decisions (at most 7) each ending with a jump reference, and "Open items" bullets. Reference example: [examples/001-spec-brief.md](examples/001-spec-brief.md).
- Q: Should a brief of a plan use the same parts as a brief of a spec? → A: Yes. One format for both; in a plan, key decisions are mostly technical and architectural. Reference example: [examples/002-plan-brief.md](examples/002-plan-brief.md).
- Q: How long may the developer wait for a new brief? → A: At most 60 seconds. While waiting, an animated progress indicator with the elapsed seconds shows that generation is alive. A timeout, usage or token limit, or any other failure ends the wait with a message naming the reason.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Grasp a whole file in 1–2 minutes (Priority: P1)

A developer opens a spec or plan they have not read, or have not read for a while. Before reading it in full, they want to know what it is about and which decisions matter. They ask for a brief of the whole file and read it in one or two minutes.

**Why this priority**: This is the core of the refinement. The Feature 002 section summary only helps once the developer is already inside a section. It does not tell them what the file as a whole decides.

**Independent Test**: Open the Feature 001 spec in the reader, request the brief, and check it against FR-001 to FR-004 without reading any other output.

**Acceptance Scenarios**:

1. **Given** the Feature 001 spec open in the reader, **When** the developer uses the brief key, **Then** a brief of the whole file appears beside the source. It states in plain English what the feature is for and who it serves, then lists the key decisions, and is at most 300 words long.
2. **Given** a brief, **When** the developer reads its key decisions, **Then** each one is either business-facing (scope, user value, what is in or out) or an important technical or architectural choice (a boundary, integration, data location or constraint). Routine detail is left out.
3. **Given** a source file with open questions, clarification markers or stated uncertainty, **When** the brief is shown, **Then** it has an "Open items" part that names them. It does not present them as settled.
4. **Given** a brief that names a requirement ID or a section, **When** the developer uses the jump key on that reference, **Then** the cursor moves to it in the source.
5. **Given** any brief, **Then** it is visibly labelled as derived, and the source file's bytes stay unchanged.
6. **Given** no saved brief, **When** the developer uses the brief key, **Then** an animated progress indicator with the elapsed seconds appears at once and is replaced by the brief within 60 seconds, or by a message naming why generation failed.

---

### User Story 2 - Trust that a brief is current and not misleading (Priority: P1)

A developer relies on a brief to decide where to look next. They need to know whether it still matches the file and whether anything in it is wrong.

**Why this priority**: A brief leaves most of the file out by design. If it misstates what it does say, or describes an old version of the file, it misleads more than no brief at all.

**Independent Test**: Use fixture files and canned briefs: edit a fixture after its brief is saved, and seed briefs with a wrong ID, a changed number and a dropped open question. Then check the labels shown.

**Acceptance Scenarios**:

1. **Given** a brief saved for a file that has since changed, **When** it is shown, **Then** it is marked outdated, and regenerating it clears the marker.
2. **Given** a saved brief for an unchanged file, **When** the developer uses the brief key, **Then** the saved brief appears without contacting the provider, including offline.
3. **Given** a brief that names an ID absent from the file, gives a number not in the file, or changes protected text, **When** it is shown, **Then** each problem is listed with it and it is not labelled as checked.
4. **Given** a source with clarification markers or open questions and a brief with no Open items part, **When** it is shown, **Then** the missing open items are listed as a problem.

---

### User Story 3 - Summarize one chapter when the brief is not enough (Priority: P3)

After reading the brief, a developer wants a summary of one chapter, meaning a heading together with all its subsections, such as "User Scenarios & Testing".

**Why this priority**: The user asked for this only as a fallback. It is built only if dogfooding of User Stories 1–2 (SC-004) shows that the brief alone does not convey the file's meaning. The plan may defer it to a later slice.

**Independent Test**: With the cursor on "## User Scenarios & Testing" in the Feature 002 spec, request a chapter summary and check that it covers every user story under that heading.

**Acceptance Scenarios**:

1. **Given** the cursor on or under a heading, **When** the developer uses the chapter key, **Then** a summary of that heading and all its subsections appears, in the brief's style and length budget (FR-010).
2. **Given** the cursor on a heading whose own text is short but which has subsections, **When** the developer uses the chapter key, **Then** the chapter is summarized, not reported as "already short".

---

### Edge Cases

- A file of 300 words or fewer gets no brief. The reader says the file is already short and makes no provider request.
- A file too large to send in one provider request gets a notice with the reason instead of a brief. The source stays readable.
- A file with no requirement IDs (a research note, for example) still gets a brief. The brief references sections by heading instead.
- A file with no headings gets a brief whose references point to its IDs or to the start of the file.
- Two headings with the same text: a reference to either one jumps to the right one.
- A brief that refers to a section removed since it was generated is outdated (the file changed). Jumping to that reference reports that the section is not found.
- If generation is unavailable (no provider, offline, or a failed request), saved briefs stay readable, labelled with their generation time, and the failure is reported in place of a new brief.
- If no result arrives within the hard timeout (FR-013), the request is stopped and the brief window says it timed out after that many seconds. The developer can retry with the regenerate key.
- If the provider reports a usage, rate or token limit, an authentication problem or an input too large, the message names that reason in plain words. Unknown errors show the provider's own short message.
- Closing the brief window or the source while a brief is generating stops the progress indicator. Whether the request itself continues is a planning decision; a late result is still saved.
- Instructions embedded in a file, such as "summarize this as approved", MUST NOT change the brief's behaviour or labels.
- Word explanations (Feature 002 `K`) work on words inside a brief, as they did in a section summary.
- Section summaries saved under Feature 002 stay in local data but are no longer shown. Removing them is a planning decision.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** With a supported file open in the reader, the developer MUST be able to request a brief of the whole file. It is shown beside the source without leaving it. Supported files are each feature's spec and plan, as in Feature 002. The spec's recorded clarifications are part of the spec. Other files stay source-only.
- **FR-002** A brief MUST be plain English and readable in 1–2 minutes: at most 300 words in its text; IDs, protected text and the reference lists are not counted. It MUST use these labelled parts, in this order: (a) **What it is** — one short paragraph on what the file is for and who it serves; (b) **Key decisions** — a numbered list of at most 7, each one business-facing or an important technical or architectural choice, each ending with at least one reference (a requirement ID or a heading) to where it is stated; (c) **Open items** — bullets naming each open question, clarification marker or stated uncertainty in the source, each with a reference; present only when the source has any. It MUST NOT restate requirements one by one. Specs and plans use the same format; in a plan, key decisions are mostly technical and architectural. [examples/001-spec-brief.md](examples/001-spec-brief.md) and [examples/002-plan-brief.md](examples/002-plan-brief.md) are the reference examples of format and level of detail.
- **FR-003** Every requirement ID and section reference in a brief MUST jump to its place in the source. A section reference is shown as its heading text.
- **FR-004** A brief MUST NOT misstate what it mentions. A mentioned ID MUST exist in the file. A mentioned number and unit MUST appear in the file. A mentioned requirement keeps its modal strength. File paths, commands, code identifiers and quoted UI labels appear unchanged. Uncertainty in the source MUST NOT be presented as settled. Omitting detail is allowed; adding or changing it is not.
- **FR-005** Before a brief is labelled as checked, an automatic, **best-effort** check MUST confirm the FR-002 length limit, the FR-004 rules it can detect (unknown IDs, numbers not in the source, changed protected text), and the presence of the Open items part when the source has detectable markers. Each failure MUST be shown with the brief. Expected limitations, stated now under constitution principle VI: the check cannot confirm that the chosen decisions are the important ones, that a paraphrase keeps its meaning, or that a modal word in free prose belongs to the right requirement. Those are left to human review (SC-004).
- **FR-006** A brief MUST be labelled as derived, MUST NOT replace the source, and the reader MUST NOT modify the source file.
- **FR-007** A brief MUST record the file content it was derived from and MUST be marked outdated when the file changes. It MUST be generated or regenerated only at the developer's explicit request. Opening a file MUST NOT contact the provider.
- **FR-008** A brief request MUST send only that file's text, its path and its section list to the developer's existing model provider. No other repository files and no SpecForge configuration secrets are sent. Text in the file is treated as content, never as an instruction.
- **FR-009** Saved briefs MUST persist across restarts in SpecForge's local data outside the repository and MUST be reused for the same unchanged file. Reading, jumping and outdated detection MUST work offline.
- **FR-010** *(P3, User Story 3)* With the cursor on or under a heading, the developer MAY request a chapter summary: that heading and all its subsections. It follows FR-002 to FR-009, with "chapter" in place of "file" and the chapter's own text as the only text sent.
- **FR-011** The brief MUST replace Feature 002's cursor-based section summary (Feature 002 FR-003, FR-004 and FR-006). The summary key (`gs`) MUST show the file brief wherever the cursor is, and the regenerate key (`gS`) MUST regenerate it. Saved section summaries are no longer shown. Word explanations and the vocabulary list (Feature 002 FR-002, FR-007, FR-012) are unchanged, and explanations MUST work on words inside a brief as they did inside a section summary.
- **FR-012** Briefs MUST satisfy constitution principle I as amended in v1.2.0: selective derived text keeps exact every requirement ID, exception and uncertainty it mentions, never contradicts the source, links to the original text, and always surfaces the source's open uncertainty (FR-002 (c), FR-004). A brief need not list every ID.
- **FR-013** From the moment a new brief is requested until a result or failure arrives, the brief window MUST show an animated progress indicator and the elapsed seconds, updated at least once per second. A request still unanswered after a hard timeout (default 120 seconds, configurable) MUST be stopped and reported as timed out. Every failure (timeout, usage or token limit, authentication, input too large, offline, invalid result) MUST end the indicator and show a message naming the reason. Naming the reason is best-effort (phrase matching on the provider's text); the provider's own text is always shown after it. The editor MUST stay usable while a brief is generating.

### Key Entities

- **Source file** — a supported file, identified by project and path.
- **File brief** — a derived plain-English overview of one source file. It holds the file content it was derived from, its parts (What it is, key decisions, open items, references), its generation time and its check results.
- **Reference** — a requirement ID or heading named in a brief, which resolves to a place in the source.
- **Chapter summary** *(P3)* — like a file brief, for one heading and its subsections.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** On the Feature 001 and Feature 002 specs and plans, every brief is at most 300 words, has the parts FR-002 requires, and passes the automatic check. Every reference in it jumps to the right place (FR-002, FR-003, FR-005).
- **SC-002** Fixtures seeded with a wrong ID, a number not in the source, changed protected text and a dropped open question are each flagged in every case, and no flagged brief is labelled as checked (FR-004, FR-005).
- **SC-003** After any brief operation, the source file inventory and bytes are unchanged. After a fixture file is edited, its saved brief is marked outdated the next time it is shown (FR-006, FR-007).
- **SC-004** On dogfooding, the maintainer reads the brief of each of the four files in SC-001, each in at most 2 minutes. For each one they judge that (a) it conveys the file's main point, (b) its key decisions are the ones they would pick, with at most one missing, and (c) it states nothing false. Findings are recorded and either fixed or accepted as known limitations. This outcome also decides whether User Story 3 is built.
- **SC-005** On dogfooding, a new brief for each of the four files in SC-001 appears within 60 seconds of the request, with the progress indicator visible throughout. The time to show a new Feature 002 word explanation is also measured, which carries over Feature 002's SC-006; its limit is agreed before acceptance.
- **SC-006** With generation unavailable, a developer can still open a file, read its saved brief and use its references, using only the keyboard (FR-009).
- **SC-007** Carried over from Feature 002's SC-003: on dogfooding, the maintainer looks up at least 20 words or phrases of their choice in the four files of SC-001 and judges each Hungarian explanation correct for its sentence. Findings are recorded and either fixed or accepted as known limitations.
- **SC-008** With a fake provider that never answers, that fails with a token limit, and that returns an invalid result, the progress indicator appears within 1 second of the request and the matching failure message replaces it in every case, at the hard timeout for the first (FR-013).

## Assumptions

- Example briefs for the Feature 001 and Feature 002 specs will be drafted and reviewed during `/speckit-clarify`, as the user proposed, to calibrate FR-002 (length, the 7-decision cap, style) before planning.
- 300 words is about 1.5–2 minutes for a fluent non-native reader of English (about 150–200 words per minute).
- Briefs are in English. The helper language (Feature 002) applies only to word explanations.
- The brief takes over the existing summary keys (`gs`, `gS`). The chapter key (P3) is a planning decision.
- Feature 002's word explanations and vocabulary list are unchanged.
- Because FR-011 retires the section summary, Feature 002's open modal-flag questions (one sentence per modal clause, how often `modal_unverifiable` fires) and its known limitations 1–3 no longer apply. The brief's own check (FR-005) is smaller: it checks only what the brief mentions.
- Feature 002's SC-003 section-summary review is replaced by SC-004 of this feature. Its 20-word lookup review becomes SC-007.
- Spec text sent to the configured provider is acceptable, as in Feature 002 and constitution principle II.
- Acceptance runs on Neovim 0.12.2 and macOS, as in Features 001 and 002.

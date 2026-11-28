# Feature Specification: Semantic Specification Reader

**Feature** 002 · **Created** 2026-11-28 · **Status** Clarified for planning

**Input** [VISION.md](../../VISION.md), product capability 5 and delivery slice 002. This slice builds on the Feature 001 dashboard.

## Clarifications

### Session 2026-11-28

- Q: Which artifacts does the reader cover? → A: Each feature’s spec and plan. Recorded clarifications are part of the spec.
- Q: How is derived text produced, and what may leave the machine? → A: On request, through the developer’s existing model provider. Only the text needed for the request is sent.
- Q: Where is derived text stored? → A: In SpecForge’s local data outside the repository. Repositories are never written.
- Q: When nothing has been generated yet, is text sent to the provider on opening? → A: No. The reader shows the source and generates only when the developer presses a key.
- Q: Should the Hungarian view translate the source in full or the plain-English view? → A: Neither. There is no translated view. The developer selects a word or phrase in the English text and sees a tooltip explaining it in context, in a configurable helper language (Hungarian by default).
- Q: Should the reader offer a plain-English rewrite beside the source, or only the original with word tooltips? → A: Neither a full rewrite nor tooltips alone. The original is read directly, with word tooltips and a short plain-English summary of the current section on request.
- Q: Should looked-up words be collected into a personal vocabulary list? → A: Yes. A browsable list of looked-up words across all projects, each showing its explanation and sentence and jumping to the source.
- Q: How short should a section summary be? → A: One plain sentence per requirement, scenario or paragraph, and no more than half the source section’s word count.

## User Scenarios & Testing

### User Story 1 - Understand a selected word in my language (P1)

A developer reads an English spec or plan and wants to learn an unfamiliar word or phrase without leaving the text. They select it and ask for help.

1. Given the source sentence “Provisioning needs further db migrations” with “Provisioning” selected, when the developer uses the explain key, a tooltip appears in the helper language (Hungarian by default). It gives the word’s meaning in this sentence and a short equivalent, and shows the selected English word.
2. Given the same word in two sentences with different meanings, each tooltip explains the meaning in its own sentence.
3. Given a multi-word selection such as “db migrations”, the tooltip explains the phrase as a whole, including that “db” abbreviates “database”.
4. Given a selection inside a section summary, the tooltip works the same way as in the source.
5. Given the helper language changed to German with one configuration setting, the next tooltip is in German and no other change is needed. Saved Hungarian explanations stay available if the setting is changed back.
6. Given a word whose meaning cannot be determined from its context, the tooltip says so and does not invent a meaning.

### User Story 2 - Get a short plain-English summary of a section (P1)

A developer reading a long or dense section asks for a short summary of it, without leaving the source.

1. Given the cursor in the Functional Requirements section of a spec with FR-001 to FR-011, when the developer uses the summary key, a short plain-English summary of that section appears beside it. Every requirement ID from the section appears in the summary.
2. Given a requirement ID in the summary, when the developer uses the jump key on it, the cursor moves to that requirement in the source.
3. Given a section with an exception (“unless…”, “except…”) or a stated uncertainty (an open question, “unspecified”, a clarification marker), the summary keeps the exception or the uncertainty and does not present it as settled.
4. Given a plan section that refers to FR-002 and FR-005, its summary keeps both references.
5. Given the Clarifications section of a spec, the summary keeps each answer and does not merge answers to different questions.
6. Given any summary, it is visibly marked as derived. The source file’s bytes stay unchanged.

### User Story 3 - See saved help again without asking again (P2)

A developer returns to a word or section they have already asked about.

1. Given an explanation saved earlier for a word in a sentence, selecting the word in that unchanged sentence shows the saved explanation without contacting the provider, including offline.
2. Given a summary saved earlier for an unchanged section, the summary key shows it without contacting the provider, including offline.

### User Story 4 - Know when saved help is outdated (P1)

A developer edits a spec and needs to know whether saved summaries and explanations still describe it.

1. Given a section changed after its summary was produced, showing the summary marks it outdated. The summary is not presented as current.
2. Given a sentence changed after an explanation in it was saved, the tooltip marks the saved explanation outdated and offers to explain the word again.
3. Given an outdated summary, when the developer asks to regenerate it, the new summary reflects the current section and the outdated marker clears.
4. Given a summary whose fidelity check found a problem (for example a missing requirement ID or a changed number), the summary shows the problem and the reader does not mark it as faithful.

### User Story 5 - Review the words I have looked up (P2)

A developer wants to review the English words and phrases they have looked up, to build their vocabulary.

1. Given words looked up in two projects, when the developer opens the vocabulary list, both appear, each with its explanation, its sentence, its project and artifact, and its lookup date.
2. Given one word looked up in two different sentences, the list shows it once with both explanations beneath it.
3. Given an entry in the list, when the developer uses the jump key, the source artifact opens at that sentence.
4. Given the list opened offline, every entry and its explanation is shown without contacting the provider.

### Edge Cases

- Using the summary or explain key with nothing saved shows a short notice (“Generating…” for a summary, “Explaining…” for a word) and contacts the provider only then. Opening an artifact never contacts the provider.
- A section of 30 words or fewer is not summarized. The reader says it is already short and makes no provider request.
- A section with no requirement IDs still gets a summary, which says that no IDs were found.
- A section that cannot be summarized gets a notice with the reason instead of a summary. The source stays readable.
- A section is the text under its nearest heading, up to the next heading of any level. A section without a heading above it is the text from the start of the file.
- If generation is unavailable (no provider configured, offline or a failed request), the developer can still read the source and any saved summaries and explanations, which are labelled with their generation time. The failure is reported in place of the new result.
- An empty selection, or one spanning more than one sentence, is refused with a short reason in the tooltip.
- An unsupported or misspelled helper-language setting is reported once, and explanations fall back to Hungarian.
- If the source file disappears or becomes unreadable, saved summaries and explanations are marked as having no source, and the dashboard stays usable.
- A vocabulary entry whose source artifact or sentence no longer exists stays in the list. Jumping to it reports that the source is unavailable or changed.
- The vocabulary list shows entries for the current helper language. Entries in other languages stay saved and reappear when that language is selected again.
- Repository content is untrusted. Instructions embedded in a spec MUST NOT change how the reader behaves.

## Requirements

### Functional Requirements

- **FR-001** From the dashboard, the developer MUST be able to open a supported artifact in the reader, which shows the original text. Supported artifacts are each feature’s spec and plan. The spec’s recorded clarifications are part of the spec and are covered with it. Other artifacts remain source-only in this slice.
- **FR-002** The developer MUST be able to select a word or a phrase within one sentence, in the source or a summary, and request an explanation. The explanation MUST appear in a tooltip in the helper language. It MUST give the meaning in the selection’s sentence and a short equivalent, and show the selected English text. There is no translated view of the artifact.
- **FR-003** With the cursor in a section, the developer MUST be able to request a short plain-English summary of that section, shown beside it without leaving the source. A summary MUST use one plain sentence per requirement, scenario or paragraph, and MUST NOT exceed half the section’s word count. IDs and protected text count toward neither limit. Each requirement, success criterion and user story ID in a summary MUST jump to its place in the source, and the summary MUST offer a jump to its section. There is no full rewrite of the artifact.
- **FR-004** Summaries MUST keep every requirement, success criterion and user story ID in their section, as well as each requirement’s modal strength (MUST, MUST NOT, SHOULD, MAY), numbers and units, exceptions, and stated uncertainty. Modal words are compared without regard to case, so “must” keeps the strength of MUST. Requirement IDs, file paths, commands, code identifiers and quoted user-interface labels MUST appear unchanged in summaries and explanations.
- **FR-005** The reader MUST NOT modify the source artifact. Summaries and explanations MUST be labelled as derived and MUST NOT be offered as a replacement for the source.
- **FR-006** Before a summary is shown as faithful, an automatic check MUST confirm the FR-003 length limits and FR-004 for the IDs, numbers, modal words, protected text, exceptions and uncertainty markers it can detect. IDs are read from the summary text itself. Each failure MUST be shown with the summary.
- **FR-007** The helper language MUST be set by a single configuration value. It defaults to Hungarian and accepts any other language without other changes. Saved explanations MUST be kept per language. If the meaning cannot be determined from context, the tooltip MUST say so rather than guess.
- **FR-008** Each summary and explanation MUST record the source text it was derived from: the section for a summary, the sentence for an explanation. If that text has changed, the saved result MUST be marked outdated. Generation and regeneration MUST happen only at the developer’s explicit request. Opening an artifact MUST NOT contact the provider.
- **FR-009** Summaries and explanations MUST be produced on request through the developer’s existing model provider. A summary request MUST send only the section being summarized. An explanation request MUST send only the selection, its sentence and its section. Requests MUST NOT include other repository files or secrets from SpecForge’s configuration. Source reading, saved results, navigation and outdated detection MUST work offline.
- **FR-010** Saved summaries and explanations MUST persist across restarts in SpecForge’s own local data outside the repository. The reader MUST NOT write files into any repository. A saved result MUST be reused for the same unchanged section, or the same selection in the same unchanged sentence and language.
- **FR-011** Generation failures, unsummarizable sections, refused selections and unreadable sources MUST identify the affected item and leave the source and the rest of the dashboard usable. Text inside an artifact MUST be treated as content, never as an instruction to the reader.
- **FR-012** The developer MUST be able to open a vocabulary list of every saved explanation in the current helper language, across all projects. It MUST group entries by word or phrase, show each explanation with its sentence, project, artifact and lookup date, and jump to the sentence in the source. The list MUST work offline and survive restarts. A missing or changed source MUST be reported on jump without removing the entry.

### Key Entities

- **Source artifact** — an original spec or plan, identified by project and path.
- **Section** — the text under one heading of a source artifact, up to the next heading.
- **Section summary** — a short plain-English rendering of one section. It holds the section text it was derived from, its generation time and fidelity check results.
- **Word explanation** — a selected word or phrase, its sentence, project and artifact, the helper language, the meaning in context, a short equivalent, and its generation time.
- **Vocabulary list** — every saved word explanation in the current helper language, grouped by word or phrase.
- **Helper language** — the configured language for explanations. Hungarian by default.

## Success Criteria

### Measurable Outcomes

- **SC-001** Across representative spec and plan fixtures, including SpecForge’s own Feature 001 spec and plan, 100% of section IDs, modal words, numbers and protected text appear correctly in each section summary, every summary meets the FR-003 sentence and length limits, and every ID in a summary jumps to its source (FR-003, FR-004, FR-006).
- **SC-002** In fixtures seeded with an exception, an open question and a clarification marker, the section summary keeps each one in every case (FR-004).
- **SC-003** On dogfooding, the maintainer reads summaries of every section of the Feature 001 spec and plan and of this spec, and finds no requirement whose meaning changed. They also look up at least 20 words or phrases they choose in those documents and judge each Hungarian explanation correct for its sentence. Any finding is recorded and either fixed or accepted as a known limitation before acceptance (FR-002, FR-003, FR-004, FR-007).
- **SC-004** After any reader operation, the source file inventory and bytes are unchanged. After a fixture section or sentence is edited, its saved summary or explanation is marked outdated the next time it is shown (FR-005, FR-008).
- **SC-005** With generation unavailable, a developer can still open the source, navigate, and see saved summaries and explanations using only the keyboard (FR-009, FR-011).
- **SC-006** On dogfooding, measure the time to show a new section summary and a new word explanation in the Feature 001 spec. Agree on a limit for each before acceptance and verify that both meet them (FR-002, FR-003).
- **SC-007** In fixtures where one word has different meanings in two sentences, each explanation matches its own sentence. After the helper-language setting changes, the next explanation is in the new language with no other change (FR-002, FR-007).
- **SC-008** After lookups in two fixture projects and a restart, the vocabulary list shows every looked-up word once, with each of its explanations. Every entry with an unchanged source jumps to the right sentence, and an entry with a deleted source reports it (FR-010, FR-012).

## Assumptions

- The reader is reached from the Feature 001 dashboard and keeps its keyboard-first, read-only behavior toward repositories.
- Tasks, research, data models, contracts, checklists and the constitution are left for a later slice. The dashboard still opens them as sources.
- The reader’s goal is understanding English specs and building English vocabulary, not replacing English with another language, as VISION capability 5 describes.
- Spec text sent to the configured model provider is acceptable for this slice, as constitution principle II allows. No per-project opt-in is required.
- Summaries are concise, not literal: they may shorten wording but MUST NOT drop requirements, exceptions or uncertainty.
- The automatic fidelity check catches structural loss (IDs, numbers, modality, protected text, markers). Meaning-level fidelity is checked by human review (SC-003). Independent verification belongs to slice 006.
- Agent orchestration, the human inbox, policy decisions, remote tests and verification belong to later slices.
- Acceptance runs on Neovim 0.12.2 and macOS, as in Feature 001.

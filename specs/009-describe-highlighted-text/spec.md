# Feature Specification: Explain highlighted text

**Feature Branch**: `009-describe-highlighted-text`

**Created**: 2026-12-07

**Status**: Draft

**Input**: User description: "I like to improve our "describe" feature, when a word is selected and we pres "K" it is explained in the selected language (hungarian) - I like to extend it for selections with "v". So If I'm on a selection, and we press K it would not describe only the word under the cursor, but the whole selection"

## Context

Feature 002 added the explain key (`K`): in the spec reader and in a file brief it explains the word under the cursor, or a selected word or phrase, in the helper language (Hungarian by default). Today a highlighted selection is explained only when it lies within one sentence. A selection that runs past a sentence or line ends, or a linewise selection, is refused. In practice the developer often highlights a clause, a whole sentence or a short paragraph they do not understand. Pressing `K` on that highlight should explain everything highlighted, never only the word under the cursor.

## Clarifications

### Session 2026-12-07

- Q: When several sentences are highlighted, what should the Hungarian tooltip contain? → A: A plain-terms explanation of what the passage says, plus short notes on hard words or abbreviations in it. It is not a translation.
- Q: How long can a highlighted passage be before it is refused? → A: Up to 5 sentences or 120 words, whichever is reached first.
- Q: Should explained passages appear in the vocabulary list? → A: No. Passages are saved, reused and marked outdated, but the vocabulary list keeps words and phrases within one sentence only.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Explain a highlighted passage (Priority: P1)

The developer highlights a stretch of text (part of a sentence, a whole sentence, or several sentences across lines) and presses the explain key. A tooltip explains the highlighted passage as a whole in the helper language: what it says, in plain terms, and the meaning of any hard words or abbreviations in it. It shows the highlighted English text it explains.

**Why this priority**: This is the request. Without it the developer must explain a passage word by word.

**Independent Test**: In a spec fixture, highlight two consecutive sentences spanning two lines, press the explain key, and check that the tooltip explains both sentences together and quotes them.

**Acceptance Scenarios**:

1. **Given** a highlighted phrase within one sentence, **When** the developer presses the explain key, **Then** the tooltip explains the whole phrase, as it does today, and not only the word under the cursor.
2. **Given** a highlight that covers a whole sentence, **When** the developer presses the explain key, **Then** the tooltip explains the sentence as a whole in the helper language.
3. **Given** a highlight that starts mid-sentence on one line and ends in a later sentence on another line, **When** the developer presses the explain key, **Then** the tooltip explains the highlighted text as one passage, read in the context of the sentences it touches.
4. **Given** a linewise highlight of whole lines within one section, **When** the developer presses the explain key, **Then** the tooltip explains those lines as one passage.
5. **Given** a highlighted passage inside a file brief, **When** the developer presses the explain key, **Then** it works the same way as in the source.

---

### User Story 2 - Reuse and outdated marking for passages (Priority: P2)

A passage explanation is saved like a word explanation, but it does not appear in the vocabulary list. Highlighting the same passage again in unchanged text shows the saved explanation without contacting the provider, including offline. If any sentence the passage touches has changed, the saved explanation is marked outdated and the developer can explain it again.

**Why this priority**: Saving and outdated detection are what make explanations trustworthy and cheap, but the first slice is usable without them.

**Independent Test**: Explain a two-sentence passage, restart, highlight it again offline and see the saved explanation. Edit the second sentence and see it marked outdated.

**Acceptance Scenarios**:

1. **Given** a passage explained earlier in unchanged text, **When** the developer highlights it again and presses the explain key, **Then** the saved explanation appears without contacting the provider.
2. **Given** a passage explained earlier, **When** any sentence it touches has changed, **Then** the tooltip marks the saved explanation outdated and offers to explain it again.
3. **Given** a saved passage explanation, **When** the developer opens the vocabulary list, **Then** the passage does not appear there. Word and phrase entries are unchanged.

### Edge Cases

- A highlight that crosses a section boundary is refused with a short reason: a passage must lie within one section.
- A highlight longer than the passage limit (FR-004) is refused with a short reason that names the limit.
- A blockwise (column) highlight is still refused with a short reason.
- A highlight made only of blank space, headings or markup with no words is refused as empty.
- A highlight that partly covers a heading line and partly body text explains only the body text within the section, or is refused if no body text remains.
- In a file brief, a highlight that reaches into a title, label, footer or reference list is refused, as today.
- If the file changed on disk before the key is pressed, the view is reloaded and the developer is asked to highlight again, as today.
- Pressing the explain key with nothing highlighted keeps today's behaviour: it explains the word under the cursor.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: When text is highlighted, the explain key MUST explain the whole highlighted text. It MUST NOT fall back to the word under the cursor. With nothing highlighted, it MUST explain the word under the cursor as today.
- **FR-002**: The developer MUST be able to explain a characterwise highlight that spans several sentences and several lines, and a linewise highlight of whole lines, provided it lies within one section of the source, or within the body text of a file brief. Blockwise highlights MUST be refused with a short reason.
- **FR-003**: A passage explanation MUST appear in the same tooltip, in the helper language. It MUST show the highlighted English text, explain what the passage says in plain terms, and add short notes on any hard words or abbreviations in it. It MUST NOT be a translation of the passage. A selection within one sentence MUST keep today's word-or-phrase explanation format.
- **FR-004**: A passage MUST NOT exceed 5 sentences or 120 words, whichever is reached first. Longer highlights MUST be refused with a reason that states the limit and suggests the file brief.
- **FR-005**: An explanation request for a passage MUST send only the highlighted text, the sentences it touches and its section, and nothing else, as Feature 002 FR-009 requires for words.
- **FR-006**: A passage explanation MUST record every sentence it touches. It MUST be reused for the same passage in the same unchanged sentences and the same helper language, and marked outdated if any of those sentences has changed. It MUST persist across restarts like word explanations.
- **FR-007**: The vocabulary list MUST NOT show passage explanations. It keeps showing word and phrase explanations from within one sentence, as in Feature 002.
- **FR-008**: Refused highlights MUST give a short reason in the tooltip and leave the source and the rest of the dashboard usable. Text in a highlighted passage MUST be treated as content, never as an instruction.

### Key Entities

- **Passage explanation**: an explanation of highlighted text that touches more than one sentence. A highlight within one sentence stays a Feature 002 word explanation. It holds the highlighted text, the sentences it touches and their fingerprints, its section, project and artifact, the helper language, the plain-terms explanation, any word notes, and its generation time. It is not listed in the vocabulary list.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In fixtures, pressing the explain key on a highlight explains the whole highlighted text in 100% of cases: within one sentence, across sentences, across lines and linewise. No case explains only the word under the cursor.
- **SC-002**: In fixtures, every highlight that crosses a section, exceeds the FR-004 limit, is blockwise or is empty is refused with a reason, and the view stays usable.
- **SC-003**: On dogfooding, the maintainer explains at least 10 passages of two or more sentences in SpecForge's own specs and judges each Hungarian explanation correct and faithful to the source. Any finding is fixed or accepted as a known limitation before acceptance.
- **SC-004**: After a restart, a saved passage explanation shows offline without contacting the provider. After any touched sentence is edited, it is marked outdated the next time it is shown.

## Assumptions

- "Highlight" means a Neovim visual selection: characterwise (`v`) and linewise (`V`). Blockwise selections stay out of scope.
- The feature applies where the explain key works today: the spec and plan reader and the file brief. The re-explain key (`gK`) gets the same passage behaviour.
- The passage limit (FR-004) keeps answers short and requests small. Larger text is served by the file brief.
- One-sentence selections keep the Feature 002 explanation format, so existing saved explanations stay valid and are reused.
- The provider, helper-language setting and storage location are unchanged from Feature 002.
- Passage explanations are best-effort prompt behaviour (constitution VI). Expected limitations: an explanation may stay close to a paraphrase of the passage, and word notes may miss a term or note an easy one. They are reviewed only against SC-003.

---
description: "Tasks for Feature 009: explain highlighted text"
---

# Tasks: Explain highlighted text

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Included, lean. The quickstart defines cases P1–P8 in `tests/reader.lua`. They run with `nvim --headless --clean -l tests/reader.lua`, using the scripted fake provider `tests/fixtures/fake_provider.sh`.

**Organization**: grouped by user story. US1 shows passage explanations. US2 adds reuse, outdated marking and vocabulary exclusion.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (a different file, with no dependency on an incomplete task)
- **[Story]**: US1 or US2

---

## Phase 1 — Setup

No setup is needed. There is no new module, dependency or configuration (plan.md).

---

## Phase 2 — Foundations (block both stories)

- [ ] T001 [P] Add `M.units_in_range(lines, start, finish, sections)` to `lua/specforge/text.lua`. Positions are `{row 1-based, col 0-based}`, inclusive. It returns `units, sec`:
  - `units` is the ordered sentence units (from `unit_spans` of the section) that overlap the range;
  - `sec` is the section holding `start`.

  It returns `nil, 'sections'` when `start` and `finish` lie in different sections (compare `M.section_at` results). It returns `{}`, `sec` when no unit overlaps, for example a heading line or blank lines only (research R2, R3).
- [ ] T002 [P] Add the `passage` request kind to `lua/specforge/provider.lua`:
  1. `M.SCHEMAS.passage`, exactly as in `contracts/provider.md`: `meaning` string, `notes` array `maxItems = 8` of `{term, note}` objects with `required = {'term','note'}` and `additionalProperties = false`, `undetermined` boolean, `required = {'meaning','notes','undetermined'}`, `additionalProperties = false`.
  2. A `kind == 'passage'` branch in the result validator. `undetermined` must be a boolean. If it is true, return `{meaning = '', notes = {}, undetermined = true}`. Otherwise `meaning` is sanitized and trimmed and must not be empty. Drop notes whose sanitized term or note is empty, and keep at most the first 8. A non-table `notes` or a non-string field is `invalid result: …`.
  3. `M.passage_prompt(language_code, language_name, selection, sentences, section_text)`. Follow `explanation_prompt`'s structure, with `marker`, `data_rule` and `block` over the selection, the touched sentences joined by a newline, and the section. Use the instructions listed in `contracts/provider.md`: 2–4 sentences in plain terms, "do not translate the passage", notes only for hard words and abbreviations (at most 8), keep IDs, paths, commands and code unchanged, and `undetermined` when the context does not settle the meaning.
- [ ] T003 [P] Add passage support to `lua/specforge/store.lua`:
  1. Add `Artifact:get_passage(heading_path, occurrence, origin, selection, language, sentence_hash, current)`. It returns:
     - `'saved', e` when an entry with `kind == 'passage'` in the same `explanation_group` has the same `sentence_hash`;
     - `'outdated', newest` when a same-group passage entry has a different `sentence_hash` and at least one of its `sentence_hashes` is not a key of `current`;
     - `'missing'` otherwise, or `'missing', nil, err` when the store cannot load (data-model.md, States).
  2. Make `Artifact:get_explanation` ignore entries with `kind == 'passage'`, so word lookups never see passages.

  `put_explanation` is reused unchanged, because `sentence_hash` is the passage identity hash.

**Checkpoint:** the helpers exist, and `tests/reader.lua` still passes unchanged.

---

## Phase 3 — User Story 1: explain a highlighted passage (P1) 🎯 MVP

**Goal:** `K` and `gK` on a `v` or `V` highlight explain the whole highlighted text. One touched sentence gives the Feature 002 word explanation. Two to five touched sentences give a passage tooltip. Over-limit, cross-section, blockwise and empty highlights are refused.

**Independent test:** quickstart P1–P4, P7 and P8.

### Tests (US1)

- [ ] T004 [US1] In `tests/reader.lua`, add a `passage(meaning, notes)` reply helper next to `explanation(...)`. T005–T009 use it, so do this first. Then add case **P1**. A multi-word `v` highlight within one sentence, with the cursor at its end, sends a request whose selection is the whole phrase and not the word under the cursor. The tooltip keeps the `Meaning in this sentence:` and `Equivalent:` format (FR-001, SC-001).
- [ ] T005 [US1] Add case **P2** in `tests/reader.lua`. A `v` highlight from mid-sentence on one line to the middle of a second sentence on the next line sends one request through the `passage` schema. The request's selection is exactly the highlighted text: it starts and ends mid-sentence and is not widened to whole sentences (R2). Check from the fake provider log that the prompt holds the highlighted text, both sentences and only that section. The tooltip shows the text, `Explanation:`, `• term — note` lines and `derived passage · hu ·` (FR-002, FR-003, FR-005).
- [ ] T006 [US1] Add case **P3** in `tests/reader.lua`. A `V` highlight of three lines starting on a section heading line explains only the body sentences, and the heading text is absent from the selection (R2).
- [ ] T007 [US1] Add case **P4** in `tests/reader.lua`. Each case shows its reason from `contracts/reader.md`, makes no provider call, and leaves the view usable:
  - a highlight across two sections;
  - a highlight touching 6 sentences;
  - a highlight of 2 sentences with more than 120 words;
  - a blockwise highlight;
  - a `V` highlight of a heading and a blank line only.
- [ ] T008 [US1] Add case **P7** in `tests/reader.lua`. In the brief window, a `v` highlight across two content lines (paragraph and decision) explains as a passage with origin `brief`. A highlight reaching into the reference list is refused with the Feature 002 reason (R6).
- [ ] T009 [US1] Add case **P8** in `tests/reader.lua`. Feed results directly to the `passage` validator:
  - undetermined;
  - an empty meaning;
  - notes with an empty term or note, which are dropped;
  - 10 notes, which are trimmed to 8;
  - an extra top-level field, which is invalid.

### Implementation (US1)

- [ ] T010 [US1] In `lua/specforge/reader.lua` `visual_selection`, accept linewise mode `V`: start `{a_row, 0}`, finish at the last column of the last line. Keep refusing blockwise with `Blockwise selections cannot be explained: select text with v or V.` Change the empty reason to `Empty selection: select a word, phrase or passage.` (contracts/reader.md).
- [ ] T011 [US1] In `lua/specforge/reader.lua` `M.explain_source`, replace the one-sentence check with `text.units_in_range` (T001):
  - On `'sections'`, refuse with `The selection spans more than one section. Select text within one section.`
  - With no unit, refuse as empty.
  - Clip the highlight by intersection with the touched units (R2): `start = max(highlight start, first unit's start)`, `finish = min(highlight finish, last unit's finish)`. This removes heading lines and blank space and never widens the highlight. Rebuild the selection with `text.squash` of `nvim_buf_get_text` over the clipped range.
  - With one unit, keep the existing word context, using the clipped selection.
  - With more than 5 units, or when `text.word_count(selection) > 120`, refuse with `The selection is longer than 5 sentences or 120 words. Use the file brief (gs) for longer text.`
  - Otherwise, with 2 to 5 units, call `M.explain_ctx` with `kind = 'passage'`, `sentences`, `sentence_hashes` (sha256 of each), `sentence_hash = text.sha256(table.concat(sentence_hashes, '\n'))`, `section_text`, `current = text.unit_hashes(lines, sec)` and `section_units` (data-model.md, Passage context).
- [ ] T012 [US1] In `lua/specforge/reader.lua` `M.explain_ctx`, branch on `ctx.kind == 'passage'`:
  - look up with `art:get_passage` (T003);
  - request with `P.passage_prompt` and `P.run('passage', …)` in the same `view.requests.explain` slot, so a new request cancels the running one;
  - save with `art:put_explanation(new, entry and entry.sentence_hash)`, as for words, an entry holding `kind = 'passage'`, `selection`, `sentences`, `sentence_hashes`, `sentence_hash`, `section_units`, `language`, `meaning`, `notes`, `undetermined` and `generated_at`, plus the group fields.

  `force` (`gK`) behaves as for words.
- [ ] T013 [US1] In `lua/specforge/reader.lua` `tip_lines` and `show_tip`, render passage entries (`e.kind == 'passage'`), and cap the tooltip height at `vim.o.lines - 4` (R8):
  1. the selection;
  2. `Explanation: <meaning>`, or the undetermined text;
  3. one `• <term> — <note>` line per note;
  4. `derived passage · <language> · <time>`.
- [ ] T014 [US1] In `lua/specforge/reader.lua` `brief_explain`, allow a multi-line highlight when every touched line's `model.kinds[row]` is a content kind (paragraph, decision or open_item). The first and last lines must stay within `text_s`/`text_e`. Otherwise refuse with the existing reasons. Collect the units as the `text.split_sentences` sentences of each touched item that overlap the highlight. Keep the selection as the highlighted text, never widened to whole sentences. Then apply the same one-unit, passage and limit rules as T011, with `origin = 'brief'`, `heading_path = M.BRIEF_HEADING` and section text `brief.brief_text(br.entry)` (R6).
- [ ] T015 [US1] Update the visual `K` and `gK` key descriptions in `M.attach` and the brief window mappings in `lua/specforge/reader.lua` to say "explain selection or passage". Run `nvim --headless --clean -l tests/reader.lua`: P1–P4, P7, P8 and every earlier case must pass.

**Checkpoint:** US1 is usable on its own (MVP). Passages are explained, saved and reused for the same unchanged highlight through `get_passage` (T003, T012). Until US2, an outdated passage shows with the word outdated label, and passages may appear in the vocabulary list.

---

## Phase 4 — User Story 2: reuse and outdated marking for passages (P2)

**Goal:** prove the reuse from US1 offline and across a restart, show the passage outdated label when a touched sentence changes, let `gK` replace it, and keep passages out of the vocabulary list.

**Independent test:** quickstart P5 and P6.

### Tests (US2)

- [ ] T016 [P] [US2] Add case **P5** in `tests/reader.lua`:
  1. Explain a two-sentence passage, then reload the reader state as earlier restart cases do.
  2. Set the fake provider to fail. The same highlight shows the saved passage with no provider call.
  3. Edit the second sentence on disk and highlight the same text. The tooltip shows `outdated: a sentence of this passage changed · gK to explain again`.
  4. `gK` saves a new entry and removes the outdated one.

  This covers FR-006 and SC-004.
- [ ] T017 [P] [US2] Add case **P6** in `tests/reader.lua`. After one word lookup and one passage lookup, `store.all_explanations('hu')` and the vocabulary buffer list only the word (FR-007).

### Implementation (US2)

- [ ] T018 [US2] In `lua/specforge/reader.lua` `tip_lines`, show the passage outdated label `outdated: a sentence of this passage changed · gK to explain again` when `model.state == 'outdated'` for a passage entry, instead of the word sentence label. (T012 already passes the outdated entry's `sentence_hash` as `replaces`.)
- [ ] T019 [US2] In `lua/specforge/store.lua` `M.all_explanations`, skip entries with `kind == 'passage'` (FR-007). Run `nvim --headless --clean -l tests/reader.lua`: P5, P6 and all earlier cases must pass.

**Checkpoint:** US1 and US2 both work.

---

## Phase 5 — Polish and cross-cutting

- [ ] T020 Update the Feature 002 key hint text if it names "word" only: `M.KEY_HINT` and `TEXT.brief_keys` in `lua/specforge/reader.lua`. Run `tests/reader.lua` again.
- [ ] T021 Run the full offline suite (`tests/offline.sh`, or each `tests/*.lua` with `nvim --headless --clean -l`). Confirm that no other feature's tests changed.
- [ ] T022 Dogfood SC-003 following `quickstart.md`. Explain at least 10 passages of two or more sentences in SpecForge's own specs and plans. Record each finding as fixed or accepted (with the best-effort limitations from the spec) in `specs/009-describe-highlighted-text/verification.md`.

---

## Dependencies

- T001, T002 and T003 have no dependencies and can run in parallel. They block both stories.
- **US1:** T010 → T011 → T012 → T013 → T014 → T015 (all in `reader.lua`, so sequential). The tests T004 → T005–T009 (one file, sequential) can be written in parallel with the implementation.
- **US2:** needs T003 and T012. T018 → T019. The tests T016 and T017 can be written in parallel.
- **Polish:** after US1 and US2.

## Parallel examples

```text
Foundations:  T001 (text.lua) ‖ T002 (provider.lua) ‖ T003 (store.lua)
US1:          tests T004 → T005…T009 (tests/reader.lua) ‖ implementation T010 → … → T015 (reader.lua)
US2:          T016 ‖ T017, then T018 → T019
```

## Implementation strategy

1. **MVP:** Foundations, then US1. This already answers the request: `K` on any `v` or `V` highlight explains the whole highlight.
2. **US2:** makes passages cheap and trustworthy (saved, offline, outdated), and keeps the vocabulary list for words.
3. **Polish and dogfooding,** then Review 1 and Review 2 at most (constitution VI).

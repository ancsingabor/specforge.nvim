# Research: Explain highlighted text

## R1 — Word explanation or passage explanation

**Decision.** Count the sentence units the highlight touches. If it touches one unit, use the Feature 002 word path unchanged, including a whole-sentence highlight. If it touches two or more, use the passage path.

**Rationale.** FR-003 keeps the one-sentence format, and clarification Q3 keeps one-sentence entries in the vocabulary list. Existing saved entries stay valid.

**Alternatives.** A separate key for passages was rejected because the user asked for `K` itself. Always using the passage path was rejected because it would orphan saved word explanations.

## R2 — Linewise highlights and heading lines

**Decision.** A `V` highlight covers its first line from column 0 to the end of its last line. The highlight is then clipped to the units it touches by intersection: it starts at the later of the highlight's start and the first touched unit's start, and ends at the earlier of the highlight's finish and the last touched unit's finish. Clipping only removes heading lines and blank space outside the units. It never widens a highlight that starts or ends mid-sentence, so only the highlighted text is explained. If no unit is touched (only headings or blank lines), the highlight is refused as empty. Blockwise stays refused.

**Rationale.** The section's heading is its first line and holds no unit, so clipping handles the "partly heading" edge case without a special rule.

## R3 — Limits and refusals

**Decision.** Refuse, in this order:
1. Blockwise highlights.
2. Empty highlights.
3. Highlights whose start and finish lie in different sections.
4. Highlights that touch more than 5 units, or whose text has more than 120 words.

Words are counted with the existing `text.word_count`, which skips IDs and protected text. The reason names the limit: "The selection is longer than 5 sentences or 120 words. Use the file brief (gs) for longer text."

**Rationale.** Reusing `word_count` keeps one definition of "word" across the reader. Skipping IDs makes the limit slightly lenient, never stricter.

## R4 — Storage

**Decision.** Store passages in the same `explanations` list of the artifact's store file, with additive fields:
- `kind = "passage"`;
- `sentences` and `sentence_hashes`, the touched units in order;
- `sentence_hash`, the SHA-256 of the ordered hashes joined by newlines;
- `meaning` and `notes`.

Entries without `kind` are word explanations. The schema version stays 1.

The existing identity and `upsert` apply unchanged, because `sentence_hash` plays the same role. A new `Artifact:get_passage` decides between saved, outdated and missing:
- **saved:** an entry in the same group has the same combined hash;
- **outdated:** an entry in the same group has a different combined hash and one of its sentence hashes is no longer in the section;
- otherwise **missing**. This covers the same text highlighted at another, unchanged place.

`store.all_explanations` skips `kind = "passage"` (FR-007).

**Rationale.** One file per artifact keeps saving, atomic writes and merging as they are. A separate list would duplicate that code.

**Alternatives.** A new store directory was rejected as duplication. Version 2 of the schema was rejected because the change is additive.

## R5 — Provider request

**Decision.** Add a new request kind `passage`, with this schema:

```json
{ "meaning": "string", "notes": [{ "term": "string", "note": "string" }], "undetermined": "boolean" }
```

`notes` has at most 8 items. The prompt asks for 2–4 sentences in the helper language that explain what the passage says in plain terms, not a translation. It asks for notes on hard words and abbreviations only, keeping IDs, paths and code unchanged, and for `undetermined` when the context does not settle the meaning. Validation sanitizes every string, requires a non-empty `meaning` unless the result is undetermined, and drops notes with an empty term or note.

**Rationale.** The word schema has no place for notes. A new kind keeps the word path byte-for-byte unchanged and its tests valid.

## R6 — File brief passages

**Decision.** Allow a brief highlight across several lines when every touched line is a content line (paragraph, decision, open item) and the highlight stays within the text columns on its first and last lines. Units are the sentences of each touched item, from `text.split_sentences`. The section is the brief body, as today. A label, title, footer or reference list in the range is refused with today's reason.

## R7 — "Only the word under the cursor"

**Finding.** The source view and the brief window already map `x` `K` to the selection path. The reported symptom most likely comes from a highlight across sentences, which today is refused, or from leaving visual mode before pressing `K`.

**Decision.** Add a regression test: with a multi-word visual highlight, the request's selection is the highlighted text and never the word under the cursor (SC-001). If dogfooding reproduces a fallback, fix it in this slice.

## R8 — Tooltip

**Decision.** A passage tooltip shows:
1. the highlighted text;
2. `Explanation:` and the meaning;
3. one `• term — note` line per note;
4. the label `derived passage · <language> · <time>`.

An outdated entry adds `outdated: a sentence of this passage changed · gK to explain again`. The tooltip height is capped at the editor height minus 4. The window is already focusable, so it can be scrolled.

# Data model: Explain highlighted text

## Passage explanation (stored)

One entry in the `explanations` list of a Feature 002 reader store file (one file per artifact, schema version 1). Fields not listed are as for a word explanation.

| Field | Type | Rule |
| --- | --- | --- |
| `kind` | `"passage"` | Absent on word explanations. |
| `heading_path`, `occurrence` | string, integer | The section that holds the whole highlight (FR-002). |
| `origin` | `"source"` or `"brief"` | As in Feature 002. |
| `selection` | string | The highlighted text, whitespace squashed, intersected with the touched units (R2). It is never widened to whole sentences. At most 120 words. |
| `sentences` | string[] | The touched units in order, 2–5 items. |
| `sentence_hashes` | string[] | SHA-256 of each item in `sentences`. |
| `sentence_hash` | string | SHA-256 of `sentence_hashes` joined by `\n`. It is the passage's identity hash. |
| `section_units` | string[] | Hashes of every unit in the section when saved, as in Feature 002. |
| `language` | string | Helper language code. |
| `meaning` | string | The plain-terms explanation. Empty when undetermined. |
| `notes` | `{term, note}[]` | At most 8 notes. Can be empty. |
| `undetermined` | boolean | |
| `generated_at` | ISO 8601 | |

**Identity:** the Feature 002 group (`heading_path`, `occurrence`, `origin`, `selection`, `language`) plus `sentence_hash`.

**States** (`Artifact:get_passage`):

```text
missing ──explain──▶ saved ──a touched sentence edited──▶ outdated ──gK──▶ saved (replaces the outdated entry)
```

- **saved:** the same group and the same `sentence_hash`.
- **outdated:** the same group, a different `sentence_hash`, and at least one of the entry's `sentence_hashes` is no longer among the section's current units. The newest such entry is shown.
- **missing:** anything else.

**Vocabulary:** entries with `kind = "passage"` are skipped (FR-007).

## Passage context (in memory)

This is built when the key is pressed and passed to `explain_ctx`:
- `origin`, `heading_path`, `occurrence`, `section_text`, `selection`;
- `sentences`, `sentence_hashes`, `sentence_hash`;
- `current`, the section's unit hashes;
- `kind = "passage"`.

A context with one sentence is a word context and has no `kind`.

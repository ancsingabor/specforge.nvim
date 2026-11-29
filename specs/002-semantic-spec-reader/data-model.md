# Data model

All derived data lives under `stdpath('state')/specforge/reader/v1/`, outside every repository (FR-010). Each source artifact has one JSON file named by `sha256(canonical project path .. "\0" .. artifact relative path)`. Writes replace the file atomically. Before each rename, the writer re-reads the current file and merges its entries by identity, so concurrent editor sessions do not lose each other's results. For the same identity, the newer `generated_at` wins. A file that fails to parse is reported for that artifact and left in place. It is never silently discarded.

## Source artifact

| Field | Rule |
| --- | --- |
| `project` | Canonical project path from the Feature 001 registry. |
| `path` | Path relative to the project, for example `specs/002-semantic-spec-reader/spec.md`. Only a feature's `spec.md` and `plan.md` are supported (FR-001). |

## Section

Derived on demand from the current file and never stored on its own.

| Field | Rule |
| --- | --- |
| `heading_path` | Headings from the top to this section, for example `Requirements › Functional Requirements`. Text before the first heading is `(start)`. |
| `occurrence` | 1 for the first section with this heading path, 2 for the next, and so on. `heading_path` and `occurrence` together identify a section. |
| `range` | First and last source line. The section ends at the next heading of any level. |
| `text_hash` | `sha256` of the section text with trailing whitespace removed from each line. |
| `units` | Sentence units used for the FR-003 sentence limit (research: list items, table rows and sentences). |
| `word_count` | Words, excluding IDs and protected text. Sections of 30 words or fewer are not summarized. |

## Section summary

| Field | Rule |
| --- | --- |
| `heading_path`, `occurrence`, `text_hash` | The section it was derived from. Outdated when the current section with the same identity has a different hash (FR-008). |
| `sentences` | Ordered list of sentence texts. IDs are extracted from the text with the same patterns as the source. The provider's own ID list is not used. |
| `generated_at` | ISO 8601 local time. |
| `provider` | The configured command name, for display only. |
| `fidelity` | `faithful` or `problems`, followed by a list of problems: `missing_id`, `modal_changed`, `modal_unverifiable`, `number_missing`, `protected_changed`, `uncertainty_missing`, `exception_missing`, `too_many_sentences` or `too_long`. Each problem has its detail. `modal_unverifiable` means the check cannot tell which requirement a modal word belongs to. It is raised when a summary sentence combines requirements of different strength, or when the source names several IDs with modal words in a sentence that does not open with one ID. Unverifiable is a problem, never a pass. |

States: missing → generating → `faithful` or `problems` → outdated (source changed) → regenerating. A generation failure leaves any previous summary in place with the error shown beside it.

## Word explanation

| Field | Rule |
| --- | --- |
| `heading_path`, `occurrence` | The section that held the selection. |
| `origin` | `source` when selected in the artifact, `summary` when selected in a section summary. |
| `selection` | The selected text exactly as in the source or summary, within one sentence (FR-002). |
| `sentence`, `sentence_hash` | The full sentence at lookup time: a source sentence, or the summary sentence when `origin` is `summary`. Reused only when the current sentence's hash matches. Otherwise, an entry with the same section, origin, selection and language whose sentence no longer exists is shown as outdated, quoting the sentence it was made for (FR-008, FR-010). |
| `section_units` | Hashes of every sentence in the section at lookup time. An entry is never offered as outdated for a sentence that was already in this list, because that sentence existed unchanged when the entry was saved. |
| `language` | Normalized ISO 639-1 code, for example `hu` or `de`. |
| `meaning` | The meaning in this sentence, in the helper language. |
| `equivalent` | A short equivalent in the helper language. |
| `undetermined` | True when the provider says the context does not determine a meaning (FR-007). The tooltip then says so, and `meaning` and `equivalent` are empty. |
| `generated_at` | ISO 8601 local time. Also shown as the lookup date in the vocabulary list. |

## Helper language

`vim.g.specforge.helper_language` takes an ISO 639-1 code or English name, matched without regard to case. It defaults to `hu`. An unknown value is reported once per session and treated as `hu`.

## Vocabulary list

A view over every word explanation, in every artifact file, whose `language` matches the current helper language (FR-012). Entries are grouped by `selection`, compared without regard to case, and sorted alphabetically. Each group lists its explanations with sentence, project name, artifact path and lookup date. The list is built from local files only. A jump goes to the stored sentence for `source` entries, and to the section heading for `summary` entries.

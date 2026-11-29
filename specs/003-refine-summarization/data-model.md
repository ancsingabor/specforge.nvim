# Data model

Derived data stays in Feature 002's store: one JSON file per source artifact under `stdpath('state')/specforge/reader/v1/`, written atomically after re-reading and merging (FR-009). This feature adds one optional field, `brief`, to that record. Schema version stays 1. Existing `summaries` and `explanations` entries are kept unchanged; `summaries` is no longer read (FR-011).

## Source file

Unchanged from Feature 002: `project` (canonical path) and `path` (relative). Only a feature's `spec.md` and `plan.md` (FR-001).

| Derived value | Rule |
| --- | --- |
| `file_hash` | `sha256` of the file's lines, each with trailing whitespace removed, joined with `\n`. |
| `word_count` | `text.word_count` of the whole file (IDs and protected text excluded). 300 or fewer: already short. Over 20,000: too large. Neither makes a request. |
| `outline` | Every section from `text.sections`, numbered `S1`, `S2`, … in file order, with its heading path. Text before the first heading is `S0` when present; `S0` is shown as *start of file*. A file without headings is all `S0`. Built at request time and sent with the file. |

## File brief (`record.brief`)

At most one per artifact; a new brief replaces the old one (newer `generated_at` wins on merge).

| Field | Rule |
| --- | --- |
| `file_hash` | The file it was derived from. Outdated when the current `file_hash` differs (FR-007). |
| `what_it_is` | One paragraph, sanitized. |
| `decisions` | 1–7 items, in order. Each `{ text, refs }`. |
| `open_items` | 0 or more items. Each `{ text, refs }`. |
| `refs` (per item) | Each ref is `{ kind = "id", id = "FR-001" }` or `{ kind = "section", heading_path, occurrence, title }`, resolved from the provider's `S<n>` token at generation time. A ref that resolved to nothing is kept as `{ kind = "unknown", raw }` and reported by the check. |
| `generated_at` | ISO 8601 local time. |
| `provider` | Command name, for display only. |
| `check` | `{ status = "checked" | "problems", problems = [{ kind, detail }] }` (below). |

States: missing → generating → `checked` or `problems` → outdated (file changed) → regenerating. A failure leaves the previous brief in place with the reason shown above it. A failure stores nothing.

## Brief check (FR-005, best-effort)

Pure function of the source lines and the brief. Every problem kind below makes the status `problems`.

| Kind | Raised when |
| --- | --- |
| `too_long` | Words in `what_it_is`, decisions and open items text (never the `refs`), excluding IDs and protected text, exceed 300. |
| `too_many_decisions` | More than 7 decisions (the schema should prevent it; a custom provider may not). |
| `no_decisions` | Zero decisions. |
| `missing_reference` | A decision or open item has no ref. |
| `unknown_reference` | A ref token or ID that is not in the file. |
| `unknown_id` | An ID written in any brief text (by `text.ids`) that is not in the file. |
| `number_not_in_source` | A number with its unit (by `text.numbers`) in the brief that the file does not contain. |
| `protected_changed` | Inline code or a quoted label in the brief that does not appear verbatim in the file. |
| `open_items_missing` | The file has an uncertainty marker (`text.uncertainty`: NEEDS CLARIFICATION, unspecified, TBD, open question) and the brief has no open items. |

Expected limitations (stated in the spec, FR-005): the check cannot judge whether the decisions are the important ones, whether a paraphrase keeps its meaning, whether a modal word in free prose belongs to the right requirement, or whether uncertainty phrased without a marker word is covered. These are left to SC-004 human review.

## Request state (in memory only)

Per source view: `pending` (with start time and spinner timer), `error` (classified reason), `short`, `too_large`, `unbriefable` (the provider's reason). Not persisted.

## Word explanation (Feature 002, extended)

A new `origin` value `brief`: the selection was made inside a brief. `heading_path` is `(brief)`, `occurrence` 1, `sentence` is the sentence of the brief line that holds the selection (a line is the paragraph or one item, without its `→` references), and the context sent is the brief text. The vocabulary list jumps to the artifact's first line for these entries.

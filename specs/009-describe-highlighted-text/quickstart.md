# Validation guide: Explain highlighted text

## Automated

```sh
nvim --headless --clean -l tests/reader.lua
```

It uses isolated state and the scripted fake provider. New cases:

| ID | Checks | Covers |
| --- | --- | --- |
| P1 | A multi-word `v` highlight within one sentence sends the whole phrase, never the cursor word, and keeps the word tooltip format. | FR-001, SC-001 |
| P2 | A `v` highlight across two sentences on two lines sends a `passage` request with the highlighted text, both sentences and the section only. The tooltip shows the explanation, the notes and the `derived passage` label. | FR-002, FR-003, FR-005 |
| P3 | A `V` highlight of three lines that starts on the heading line clips the heading out and explains the body sentences. | FR-002, edge cases |
| P4 | Refusals: across sections, 6 sentences, more than 120 words, blockwise, and headings only. Each shows its reason, makes no request, and leaves the view usable. | FR-004, FR-008, SC-002 |
| P5 | After a restart, with the fake provider set to fail, the same highlight shows the saved passage. After editing the second sentence it shows outdated, and `gK` replaces it. | FR-006, SC-004 |
| P6 | The vocabulary list after word and passage lookups lists only the words. | FR-007 |
| P7 | A brief highlight across two content lines explains as a passage. A range including the reference list is refused. | FR-002 (brief) |
| P8 | `provider.validate('passage', …)`: undetermined, empty meaning, notes with empty fields, more than 8 notes, extra fields. | FR-003, FR-008 |

All Feature 002 and 003 cases in `tests/reader.lua` must still pass.

## Dogfooding (SC-003)

1. Open a SpecForge spec from the dashboard, for example `specs/007-waiting-agents/spec.md`.
2. Highlight two or more sentences with `v` or `V` and press `K`. Do this for at least 10 passages across specs and plans.
3. For each, judge whether the Hungarian explanation is correct and faithful, and is an explanation rather than a translation.
4. Record each finding in `verification.md` as fixed or accepted as a known limitation.

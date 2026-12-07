# Reader keys: changes for Feature 009

This updates the [Feature 002 reader contract](../../002-semantic-spec-reader/contracts/reader.md). Unlisted rows are unchanged.

## Source view

| Key | Mode | Action and observable result |
| --- | --- | --- |
| `K` | Visual, characterwise or linewise | Explain the highlighted text. If it touches one sentence, show a word explanation as in Feature 002. If it touches 2–5 sentences in one section, with at most 120 words, show a passage explanation. A highlight that is empty or blockwise, crosses a section, or is over the limit is refused with the reason in the tooltip. |
| `gK` | Visual | The same, explaining again even if a saved explanation exists. |

**Passage tooltip.** It shows the highlighted text, then `Explanation:` and the plain-terms explanation in the helper language, then one `• term — note` line per note, then `derived passage · <language> · <time>`. An outdated passage adds `outdated: a sentence of this passage changed · gK to explain again`. "Explaining…", errors and "Not saved" lines are as in Feature 002. The height is capped at the editor height minus 4.

**Refusal reasons:**

| Case | Reason |
| --- | --- |
| Crosses a section | `The selection spans more than one section. Select text within one section.` |
| Over the limit | `The selection is longer than 5 sentences or 120 words. Use the file brief (gs) for longer text.` |
| Blockwise | `Blockwise selections cannot be explained: select text with v or V.` |
| Empty, or only headings or blank lines | `Empty selection: select a word, phrase or passage.` |

## File brief window

`K` and `gK` in visual mode work the same way across content lines. A range that includes a title, label, footer or reference list is refused with the Feature 002 reason.

## Vocabulary list

Unchanged. Passage explanations are not listed.

# Reader keys and views

Opening a feature's `spec.md` or `plan.md` from the dashboard shows the Feature 001 read-only source view with the reader attached. Other artifacts open as before, without reader keys. Opening never contacts the provider (FR-008). The view's first line of virtual text names the reader keys.

## Source view

| Key | Mode | Action and observable result |
| --- | --- | --- |
| `K` | Normal | Explain the word under the cursor in its sentence. |
| `K` | Visual (characterwise) | Explain the selected phrase. A selection that is empty, linewise, blockwise or spans more than one sentence is refused with the reason in a tooltip. |
| `gK` | Normal or visual | Explain again even if a saved explanation exists, replacing an outdated one. |
| `gs` | Normal | Show the summary of the section under the cursor in the summary window. If none is saved, show “Generating…” and request one. |
| `gS` | Normal | Regenerate the section summary. |

**Tooltip.** A floating window beside the selection, closed when the cursor moves or with `q`. It shows the selected English text, then the meaning in this sentence and a short equivalent in the helper language, then a label: `derived · <language> · <time>`. A saved explanation whose sentence has changed is labelled `outdated: explained for the earlier sentence “<sentence it was made for>” · gK to explain again`. It is offered only when the current sentence has no exact match and was not already present, unchanged, when the explanation was saved. When the context does not determine a meaning, the tooltip says so in the helper language. While a request is running, the tooltip shows “Explaining…”. A failure replaces that line with the reason.

**Summary window.** One read-only split to the right of the source, reused per source view. It shows the section heading path, the summary sentences and a label: `derived summary · <time>`, with `faithful` or a list of fidelity problems. An outdated summary is labelled `outdated: section changed · gS to regenerate` above its text. While a request is running, it shows “Generating…”. A section of 30 words or fewer shows “This section is already short.” and makes no request. A summary of a section without IDs adds the line “No requirement IDs in this section.”

| Key in summary window | Action |
| --- | --- |
| `<CR>` on an ID | Move the source cursor to that ID's line and highlight it briefly. |
| `<CR>` on the heading line | Move the source cursor to the section's heading and highlight the section briefly. |
| `K`, `gK` | Explain words in the summary, using the summary sentence as context. |
| `q` | Close the summary window. |

## Vocabulary list

Open it with `v` on the dashboard or with `:SpecForgeVocabulary`. It is a read-only buffer grouped by word or phrase, alphabetical, for the current helper language (FR-012). Each explanation shows its meaning, equivalent, sentence, project name, artifact path and lookup date.

| Key | Action |
| --- | --- |
| `j` / `k` | Move between rows. |
| `<CR>` | Open the artifact in the read-only source view at the stored sentence, or at the section heading for an explanation made inside a summary. If the file is missing, or the sentence or section is no longer present, show an item-level message and keep the list. |
| `q` | Close the list. |

## Configuration

```lua
vim.g.specforge = {
  helper_language = 'hu',   -- ISO 639-1 code or English name; default 'hu'
  provider = 'claude',      -- preset name, or a command list (see provider.md)
  provider_timeout_ms = 90000,
}
```

An unknown language is reported once with `vim.notify` and treated as `hu`. A missing or failing provider command is reported in the tooltip or summary window. Reading, saved results, navigation and the vocabulary list keep working (FR-009, FR-011).

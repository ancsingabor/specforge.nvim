# Reader keys and brief window

Changes to Feature 002's [reader contract](../../002-semantic-spec-reader/contracts/reader.md). Everything not listed here (tooltips, `K`/`gK`, vocabulary list) is unchanged.

## Source view

| Key | Mode | Action and observable result |
| --- | --- | --- |
| `gs` | Normal | Show the brief of the whole file in the brief window, wherever the cursor is (FR-011). If none is saved, start generating one. |
| `gS` | Normal | Regenerate the brief, even if a current one is saved. |

The key hint reads: `SpecForge reader: K explain · gK explain again · gs brief · gS regenerate`.

## Brief window

One read-only split to the right of the source, reused per source view, replacing the summary window.

```text
Brief · specs/001-project-workflow-observer/spec.md

What it is
  Feature 001 gives a developer one read-only Neovim dashboard …

Key decisions
  1. Discovery searches only folders you approve. … → FR-001
  2. A project is recognized by the standard SpecForge layout … → FR-002
  …

Open items
  • Time limits for discovery and refresh are not set. … → SC-005
  • The oldest supported Neovim version is unspecified … → Assumptions

derived brief · 2026-11-29 14:02 · checked
[Enter] jump  [K] explain  [gS] regenerate  [q] close
```

| Element | Rule |
| --- | --- |
| Title line | `Brief · <artifact path>`. |
| Parts | Labels `What it is`, `Key decisions` (numbered), `Open items` (bullets, only when present), in that order (FR-002). Long lines wrap in the window; they are not split in the buffer. |
| References | Each item ends with `→` and its refs, comma-separated. An ID shows as written; a section shows its heading title (last part of the heading path). An unresolved ref shows as `?<raw>`. `S0` shows as *start of file* and jumps to line 1. |
| Footer label | `derived brief · <time> · checked` (`· checked against the earlier file` when outdated), or `· problems:` followed by one line per problem (`<kind>: <detail>`). An outdated brief shows `outdated: file changed · gS to regenerate` above the parts. A save failure adds `Not saved: <reason>`. |
| Progress | While generating, the line under the title is `<spinner> Generating brief… <n> s`, updated every 250 ms. A previous brief, if any, stays visible below it, labelled outdated or with its time. |
| Failure | The progress line is replaced by `Brief failed: <reason>` (see [provider contract](provider.md#failure-reasons)). The previous brief, if any, stays visible. |
| Short file | `This file is already short (<n> words).` No request. |
| Too large | `This file is too large for a brief (<n> words; limit 20,000).` No request. |
| Unbriefable | `Cannot brief this file: <provider reason>`. Nothing stored. |
| No source | `no source: <reason>`; a saved brief stays readable with its time. |

| Key in brief window | Action |
| --- | --- |
| `<CR>` on a reference | Jump the source cursor to that ID or section heading and highlight it briefly. With the cursor elsewhere on an item line with exactly one ref, jump to it. A section that no longer exists reports “Section not found: <title>”; an ID that no longer exists reports “<ID> is not in the source.” |
| `K`, `gK` | Explain a word or phrase in the brief (origin `brief`). Refused on the title, labels, footer and reference lists. |
| `gS` | Regenerate. |
| `q` | Close the window (a tooltip first, if open). Closing does not cancel a running request; its result is saved. Wiping the source buffer does cancel it (nothing is saved); closing only the source window does not. |

## Configuration

```lua
vim.g.specforge = {
  helper_language = 'hu',
  provider = 'claude',
  provider_timeout_ms = 120000, -- default raised from 90000 (FR-013)
}
```

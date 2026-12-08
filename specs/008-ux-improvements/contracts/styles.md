# Contract: Styles and where they apply (008)

## Style names (public; the developer may define any of them)

| Name | Default | Applied to |
| --- | --- | --- |
| `SpecForgeAgentBlocked` | `DiagnosticError` | the state word `blocked` on agent rows; the `!` mark in the dashboard's Inbox section and the inbox list |
| `SpecForgeAgentWaiting` | `DiagnosticWarn` | the `?` mark |
| `SpecForgeAgentWorking` | `DiagnosticInfo` | `working` |
| `SpecForgeAgentStarting` | `DiagnosticHint` | `starting` |
| `SpecForgeAgentIdle` / `SpecForgeAgentDone` | `DiagnosticOk` | `idle` / `done` |
| `SpecForgeAgentUnknown` / `SpecForgeAgentEnded` | `Comment` | `unknown` / `ended` |
| `SpecForgeFeatureActive` | `Title` | the feature id on a feature row with at least one agent that has not ended |
| `SpecForgeDim` | `Comment`'s colour, not italic (dogfooding) | the whole of each artifact row, including the Constitution row; the `· Herdr: <label>` suffix |
| `SpecForgeAgentText` | `Comment` | inbox detail: choice lines, the recent-output and context lines, and a blocked label shown in place of a question |
| `SpecForgeQuestion` | `Visual` background (else `CursorLine`), bold; whole line | inbox detail: every question line, wrapped lines included; dashboard Inbox section: the question excerpt only (from its start column to the end of the excerpt, not the judge suffix) |

The state counts on a feature row ("agents: 1 blocked, 2 working") are not coloured, to keep the row calm. Each count's state word carries the colour only on agent rows.

## Never styled by agent-text or question styles

Headings ("Inbox — N waiting", "Question (reported by the agent …)", "Waiting for a reply …", "Choices"), the key lines (`[j/k] …`, `Keys: …`), judge and decision lines (`policy.lines`), notices, separators, and every dashboard row other than those listed above.

## Legend

The dashboard's `?` key opens a small window that lists each style with a sample drawn in it and what it means (`ui.LEGEND`). `q`, `?` or `Esc` closes it. Added in dogfooding, at the maintainer's request. Its last rows have no style: they explain the agent row's `[by tag]`, `[by branch]`, `[by current feature]` and `Herdr: <name>`.

## Rules

- Styles are defined with `default = true` and defined again on `ColorScheme` (FR-001, FR-002). `SpecForgeDim` and `SpecForgeQuestion` cannot be links; they are set only while empty or still holding what SpecForge last set.
- Every styled role keeps its text: state words, `!`, `?`, "Herdr:" (FR-003).
- Marks are computed from SpecForge's own layout only (FR-010). Agent text that contains `Keys:`, `!`, or any styled-looking text is styled as agent text, or not at all on the dashboard.
- `inbox.line_for(it)` returns `text, qcol, qend`: the byte range of the question excerpt, or nil when there is none.

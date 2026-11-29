# Implementation Plan: Refine Summarization — File Brief

**Feature** 003-refine-summarization · **Git branch at planning** 003-refine-summarization · **Date** 2026-11-29 · [Specification](spec.md)

## Summary

Replace Feature 002's cursor-based section summary with a brief of the whole spec or plan. `gs` opens the brief window; `gS` regenerates. The provider returns structured parts (purpose, at most 7 decisions, open items), each item with references to IDs or numbered sections. SpecForge renders the labelled format, resolves references to jump targets, and runs a small best-effort check of what the brief mentions. While a brief is generating, the window shows a spinner and elapsed seconds; failures show a plain-word reason. Briefs are saved per artifact in the existing store and marked outdated when the file changes. A real-provider probe took 11 s on the largest current spec. The P3 chapter summary is not planned now: SC-004 dogfooding decides whether it becomes a follow-up.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua inside Neovim 0.12.2 on macOS, bundled APIs only (`vim.system`, `vim.uv` timers, floating and split windows), as in Feature 002. |
| Provider | Unchanged command contract and `claude` preset (Claude Code 2.1.332). New `brief` request kind and schema; `summary` kind removed. See [provider contract](contracts/provider.md). |
| Storage | Existing per-artifact JSON record, schema v1, with a new optional `brief` field. See [data model](data-model.md). |
| Configuration | `vim.g.specforge`; `provider_timeout_ms` default raised to 120 s. No new settings. |
| Validation | Headless `tests/reader.lua` with the extended fake provider, also under `tests/offline.sh`; then dogfooding for SC-004, SC-005, SC-007. See [validation guide](quickstart.md). |
| Performance | Target ≤ 60 s per new brief (SC-005); probe: 11 s for a 2,667-word spec. Spinner updates every 250 ms. Saved briefs show without a request. |
| Scale | One brief per artifact. Files from 301 to 20,000 words are briefed; current files are 435–2,667 words. |

## Constitution Check

Constitution v1.2.0.

| Principles | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. A brief is selective derived text: it links to the source, is labelled derived, and must match what it mentions and state open uncertainty. | Rendering adds the `derived brief` label and an outdated state. The local check flags unknown IDs and references, numbers not in the source, changed protected text and missing open items. The source view stays read-only. |
| II — local-first | Pass. Editor work is local; inference uses the existing provider. | Same provider command. Saved briefs, jumps and outdated detection work offline. |
| III — deterministic coordination | Pass. No agents or execution state. | Request states derive from the stored `file_hash` and the current file. The `checked` label comes only from the local check, never from provider text. |
| IV — bounded autonomy | Pass. The provider has no tools. | Preset flags unchanged; empty temporary directory; returned text is sanitized and never executed. |
| V — isolation and security | Pass. Only the file text and outline are sent. | Request content table in the provider contract. File text sits in the delimited data block. Tests use synthetic fixtures. |
| VI — evidence-based completion | Pass. Two-review budget applies. The brief check is declared best-effort with expected limitations in the spec (FR-005). | The validation guide maps every FR and SC to a headless case or dogfooding. Review 1 judges the check only against its stated scope. |
| VII — replaceable integrations | Pass. Provider stays behind its contract. | New kind and schema documented; flags and timing validated against the installed CLI (research probe). No new dependency. |
| VIII — incremental delivery | Pass. One slice, dogfooded on SpecForge. | Removes the section summary and `fidelity.lua` instead of keeping two paths. The P3 chapter summary is deferred until SC-004 shows a need. |

No violations, so Complexity Tracking is omitted.

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Reader keys and brief window](contracts/reader.md) · [Provider brief request](contracts/provider.md) · [Validation guide](quickstart.md) · [Reference examples](examples/)

### Source code (repository root)

- `lua/specforge/brief.lua` (new, pure): file hash, word count and size guards, numbered outline, reference resolution, the brief check, and the line model for rendering (each line's kind and refs).
- `lua/specforge/provider.lua`: `brief` schema, `brief_prompt(path, outline, lines)`, result validation; remove the `summary` kind; failure classification shared by both kinds; default timeout 120 s.
- `lua/specforge/reader.lua`: replace `M.summarize` and the summary window with `M.brief` and the brief window (render, spinner timer, `<CR>` jumps, `K` with origin `brief`, `gS`); new key hint and `gs`/`gS` descriptions.
- `lua/specforge/store.lua`: `Artifact:get_brief(file_hash)` and `Artifact:put_brief(entry)`; keep `summaries` parsing so old records stay valid.
- `lua/specforge/vocabulary.lua`: jump for origin `brief` opens the artifact at line 1.
- `lua/specforge/fidelity.lua`: deleted.
- `tests/reader.lua`: replace section-summary cases with brief cases from the validation guide; keep explanation and vocabulary cases.
- `tests/fixtures/fake_provider.sh`: detect the `BRIEF` kind; add `limit`, `auth`, `toolong`, `offline` modes.

Order: `brief.lua` and its tests first (pure), then provider kind and failure classification against the fake command, then store, then the reader window and spinner, then removal of the summary path and `fidelity.lua`, then dogfooding.

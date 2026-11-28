# Implementation Plan: Semantic Specification Reader

**Feature** 002-semantic-spec-reader · **Git branch at planning** 002-semantic-spec-reader · **Date** 2026-11-28 · [Specification](spec.md)

## Summary

Extend the Feature 001 plugin's read-only source view for spec and plan files. `K` explains a selected word or phrase in its sentence, in the helper language, in a tooltip. `gs` shows a plain-English summary of the current section in a side window, with IDs that jump to the source. Each request goes, on demand only, to a configured local provider command (a Claude Code preset by default). The command runs with no tools, in an empty directory. Summaries pass a local fidelity check. Results are saved per artifact in Neovim's state directory, marked outdated when their section or sentence changes, and collected into a vocabulary list.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua inside Neovim 0.12.2 on macOS. Bundled Neovim APIs only: floating windows, `vim.system`, `vim.fn.sha256`, `vim.json`. |
| Provider | A local command that reads a prompt on stdin and writes JSON on stdout. The `claude` preset was validated against Claude Code 2.1.332 (`structured_output` from `--json-schema`). See [provider contract](contracts/provider.md). |
| Storage | One JSON file per source artifact under `stdpath('state')/specforge/reader/v1/`, written atomically, as the registry is. |
| Configuration | `vim.g.specforge` with `helper_language` (default `hu`), `provider` and `provider_timeout_ms`. |
| Validation | Headless Neovim suite with a fake provider command, also run under `tests/offline.sh`. Then dogfooding with the real provider for SC-003 and SC-006. |
| Scale and performance | One request per user action. The section is the largest unit sent. Storage holds hundreds of entries, and the vocabulary list scans them locally. Response limits are measured and agreed during dogfooding (SC-006). |

## Constitution Check

Constitution v1.0.1.

| Principles | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. Derived text links to the source and keeps IDs, exceptions and uncertainty. The source is never written. | The fidelity check enforces IDs, modal words, numbers, protected text, exceptions, uncertainty and length before a summary is shown as faithful. Every result is labelled derived, with an outdated state. The source view stays read-only. |
| II — local-first | Pass. The editor work is local. Inference uses an existing provider, as allowed. | The provider is a local CLI that uses the developer's own login. Reading, saved results, navigation and the vocabulary list work offline. |
| III — deterministic coordination | Pass. The reader runs no agents and has no execution state. | Generation states (missing, generating, saved, outdated, failed) are derived from stored hashes and the current file. No result is inferred from provider prose alone: it must match the schema. |
| IV — bounded autonomy | Pass. The provider gets no tools and cannot act. | `--tools ""`, `--strict-mcp-config` and `--safe-mode`, run in an empty temporary directory. Returned text is never executed. |
| V — isolation and security | Pass. Requests are limited to the selection, sentence and section. | The request content table in the provider contract excludes other files and configuration. Artifact text is sent as delimited data, and output is sanitized. Tests use synthetic fixtures. |
| VI — verification | Pass. Independent review maps FRs and SCs to evidence and the tested commit. | The validation guide maps every FR to a headless case and SC-003 and SC-006 to dogfooding. |
| VII — replaceable integrations | Pass. The provider sits behind an explicit contract. | The command contract allows other CLIs. The preset's flags were checked against the installed version. No new dependency: the ISO 639-1 table is bundled data. |
| VIII — incremental delivery | Pass. One slice, dogfooded on SpecForge. | Word explanations (P1) work without summaries, and summaries without the vocabulary list (P2). |

No violations, so Complexity Tracking is omitted.

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Reader keys and views](contracts/reader.md) · [Provider command](contracts/provider.md) · [Validation guide](quickstart.md)

### Source code (proposed, repository root)

- `plugin/specforge.lua` also registers `:SpecForgeVocabulary`.
- `lua/specforge/dashboard.lua` attaches the reader when `_show_readonly` opens a spec or plan, and adds the `v` key.
- `lua/specforge/reader.lua` owns reader keys, the tooltip, the summary window and request lifecycle per source view.
- `lua/specforge/text.lua` splits sections and sentence units, counts words and finds IDs and protected text. It is pure and has no editor state.
- `lua/specforge/fidelity.lua` compares a section with a summary and returns problems.
- `lua/specforge/provider.lua` builds prompts, runs the configured command and validates results against the schemas.
- `lua/specforge/store.lua` reads and writes per-artifact result files and builds the vocabulary index.
- `lua/specforge/languages.lua` holds the ISO 639-1 table and normalizes `helper_language`.
- `lua/specforge/vocabulary.lua` owns the vocabulary list buffer.
- `tests/reader.lua` holds the headless acceptance cases. `tests/fixtures/fake_provider.sh` holds the scripted provider. `tests/offline.sh` runs both suites.

Build and test the pure parts first (`text`, `fidelity`, `languages`), then `store` and `provider` against the fake command. Then connect word explanations (US1, US3), summaries (US2, US4) and the vocabulary list (US5), and finish with dogfooding.

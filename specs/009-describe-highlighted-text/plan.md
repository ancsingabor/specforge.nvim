# Implementation Plan: Explain highlighted text

**Feature** 009-describe-highlighted-text · **Date** 2026-12-07 · [Specification](spec.md)

## Summary

`K` and `gK` on a visual selection already explain a word or phrase within one sentence (Feature 002). This slice lets a selection touch up to 5 sentences (and at most 120 words) within one section, characterwise or linewise, in the source view and in the file brief.

- **One sentence touched:** the Feature 002 word explanation, unchanged in format, storage and vocabulary listing (R1).
- **Two to five sentences touched:** a new **passage explanation**. It has its own provider request kind and schema (an explanation plus word notes, R5). It is saved in the same per-artifact store with `kind = "passage"` (R4). It is kept out of the vocabulary list (FR-007).
- **Refusals:** a highlight that crosses a section, exceeds the limit, is blockwise or empty gets a short reason, as today (R3).

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua in Neovim 0.12.2. Bundled APIs only. No new dependency. |
| Modules changed | `reader.lua` (selection, passage context, tooltip), `provider.lua` (passage schema, prompt, validation), `store.lua` (passage lookup, vocabulary filter), `text.lua` (units touched by a range). No new module. |
| Model provider | Only through Feature 002's `provider.run`, with a new `passage` request kind. See the [provider contract](contracts/provider.md). |
| Storage | The Feature 002 reader store (`stdpath('state')/specforge/reader/v1`), schema version 1, with additive fields only. See the [data model](data-model.md). |
| Validation | `tests/reader.lua` with the scripted fake provider, plus dogfooding (SC-003). See the [validation guide](quickstart.md). |
| Performance | Selection handling is local and immediate. The provider round trip is the same as a word explanation's. |
| Scale | A passage is at most 5 sentences and 120 words, so a request is at most one section plus that text. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass. Explanations are derived text. | The tooltip shows the highlighted source text and a `derived passage` label. The prompt forbids translating the passage, and the store never touches the source. |
| II — local-first | Pass | The provider is contacted only when the key is pressed and no saved passage explanation exists. Saved ones show offline. |
| III — deterministic coordination | Not affected | — |
| IV — bounded autonomy | Not affected | No actions. The model output is display text only. |
| V — isolation and security | Pass. Artifact text is untrusted. | The passage, its sentences and its section go in delimited data blocks (FR-005, FR-008). The output is sanitized and validated against a closed schema. Tests use isolated state and the fake provider. |
| VI — evidence-based completion | Pass. The spec marks passage explanation as best-effort, with its limitations stated. | Each FR and SC maps to a test in the [validation guide](quickstart.md). Two reviews at most. |
| VII — replaceable integrations | Pass | A new request kind on the existing provider contract. Custom providers get the same prompt and must return the new schema. No vendor-specific code. |
| VIII — incremental delivery | Pass | Extensions to four existing modules. Dogfooded on SpecForge's own specs. |

There are no violations, so Complexity Tracking is omitted.

**New abstractions, justified (VII):** the `passage` request kind and result schema. FR-003 requires word notes, and the Feature 002 word schema (`meaning`, `equivalent`) cannot carry them.

## Project Structure

### Documentation (this feature)

```text
specs/009-describe-highlighted-text/
├── spec.md
├── plan.md            # this file
├── research.md        # R1–R8
├── data-model.md      # passage explanation record
├── quickstart.md      # validation guide
├── contracts/
│   ├── reader.md      # key and tooltip changes
│   └── provider.md    # passage request and schema
└── tasks.md           # /speckit-tasks
```

### Source code

```text
lua/specforge/
├── reader.lua      # visual selection (v and V), passage context, brief passages, tooltip
├── provider.lua    # SCHEMAS.passage, passage_prompt, validate('passage')
├── store.lua       # Artifact:get_passage, vocabulary filter
└── text.lua        # units_in_range
tests/
└── reader.lua      # new passage cases (P1–P8)
```

**Structure decision:** the existing single-plugin layout. Every change sits next to the Feature 002 code it extends.

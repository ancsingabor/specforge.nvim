# Implementation Plan: Project Discovery & Workflow Observer

**Feature** 001-project-workflow-observer · **Git branch at planning** main · **Date** 2026-11-28 · [Specification](spec.md)

## Summary

Ship a local Neovim plugin. A read-only scratch buffer lists registered checkouts and their features. Discovery walks an explicitly selected root. Refresh reads the standard Spec Kit artifacts in registered checkouts and publishes a separate observation per feature. Source navigation opens the selected original file.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | Lua inside Neovim 0.12.2 on macOS. Use bundled Neovim APIs only. |
| Storage | Registry entries under Neovim's user state directory. Keep observations in memory. |
| Integration | Read the Spec Kit filesystem layout. Treat paths and file contents as data. |
| Validation | Local headless Neovim with temporary fixture directories, followed by keyboard-driven dogfooding. |
| Scale and performance | Bound concurrent directory reads, not depth. Record workspace size and separate discovery/refresh timings on the developer's Mac; agree and check limits per SC-005. |

## Constitution Check

| Principles | Before research | After design |
| --- | --- | --- |
| I, III — integrity and state | Pass. Observe original files and keep phase separate from execution. | The reader contract defines evidence, unknown reasons and failed refresh behavior. Opening a file preserves its contents. |
| II, IV, V — locality, permission and isolation | Pass. All work is local and user-scoped. | Discovery requires an approved root. Registry writes are outside checkouts. No agent, remote execution, merge or deployment action exists. |
| VI — verification | Pass. Require independent review against requirement IDs and tested revision. | The validation guide maps cases to FRs and SCs. Acceptance needs actual results and timings. |
| VII, VIII — integrations and delivery | Pass. One independently useful editor feature. | The reader contract follows local conventions. Headless fixtures test boundaries; SpecForge provides the first real workspace. |

## Project Structure

### Documentation (this feature)

[Research](research.md) · [Data model](data-model.md) · [Dashboard](contracts/dashboard.md) · [Layout reader](contracts/layout.md) · [Validation guide](quickstart.md)

### Source code (proposed, repository root)

- `plugin/specforge.lua` registers the editor command. Load feature code on invocation.
- `lua/specforge/dashboard.lua` owns the buffer, keyboard actions and refresh lifecycle.
- `lua/specforge/registry.lua` reads and updates checkout membership.
- `lua/specforge/observer.lua` discovers roots, reads features and derives observations.
- `tests/observer.lua` runs the headless acceptance cases using disposable fixtures.

Build and verify the local reader and registry boundaries, then connect dashboard actions and exercise the whole flow. A single plugin keeps ownership of filesystem reads, user state and rendering explicit.

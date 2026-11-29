# Example brief: Feature 002 plan

Reference example agreed in `/speckit-clarify` on 2026-11-29: plans use the same format as specs. Hand-drafted from `specs/002-semantic-spec-reader/plan.md`; about 210 words. It shows the expected format and level of detail, not exact wording.

---

**What it is.** The plan for Feature 002 builds the reader into the existing Neovim plugin: `K` explains a word in a tooltip, `gs` summarizes the current section in a side window. It is plain Lua inside Neovim 0.12.2 with no new dependencies.

**Key decisions**

1. Model requests go to a local command (a Claude Code preset by default) that reads a prompt and returns JSON. It runs with no tools in an empty folder, so it cannot act on anything. → Technical Context; Constitution Check IV
2. Only the selection, its sentence and its section are sent. → Constitution Check V
3. Results are saved per file in Neovim's state folder, outside the repository, and marked outdated by comparing content fingerprints. → Technical Context
4. A local fidelity check must pass before a summary is labelled faithful. → Constitution Check I
5. One setting, `helper_language` (default Hungarian), picks the explanation language. → Technical Context
6. Tests run in headless Neovim against a fake provider, also with the network blocked. → Technical Context
7. Build order: pure text logic first, then storage and the provider, then the user-facing features. → Project Structure

**Open items**

- Response-time limits are measured and agreed during dogfooding. → Technical Context

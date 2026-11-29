# Example brief: Feature 001 spec

Reference example agreed in `/speckit-clarify` on 2026-11-29 (format A). Hand-drafted from `specs/001-project-workflow-observer/spec.md` (1,642 words); about 230 words. It shows the expected format and level of detail, not exact wording.

---

**What it is.** Feature 001 gives a developer one read-only Neovim dashboard that lists their Spec Kit projects and features, shows how far each feature has got, and opens its files. It is SpecForge's first slice; later slices build on it.

**Key decisions**

1. Discovery searches only folders you approve. It never scans your home folder, never follows links outside those folders, and stops at each project it finds. → FR-001
2. A project is recognized by the standard SpecForge layout (Spec Kit 1.4.0). Each Git worktree is a separate entry. → FR-002
3. Phase comes only from which files exist (spec → plan → task list). Any other combination is "Phase unknown" with a reason; nothing is guessed. → FR-004
4. Agent status is always "unavailable" in this slice. Files never prove that an agent is running or finished. → FR-005
5. The dashboard refreshes once when opened, then only on request. Finding new projects is a separate action. → FR-006
6. Old observations are not marked outdated just because of their age, only when a refresh fails. → FR-004
7. Everything works offline, without an AI model, and never changes the repositories. → FR-008

**Open items**

- Time limits for discovery and refresh are not set. They will be measured on the developer's Mac and agreed before acceptance. → SC-005
- The oldest supported Neovim version is unspecified; tests use 0.12.2. → Assumptions

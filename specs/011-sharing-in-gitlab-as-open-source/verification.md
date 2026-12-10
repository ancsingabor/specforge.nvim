# Verification: Open-Source Release Readiness

## Implementer record (T014–T020)

**Tested state:** `f04b74d` on branch `011-sharing-in-gitlab-as-open-source` (the
implementation of T001–T016 and T018, on top of `d8ffefa`, the 011 documents). This file
and the task marks come after it.

**Environment:** macOS (Darwin 27.2), Neovim 0.12.2, git 2.54.0, gitleaks 8.30.1.

| Runner | Result |
| --- | --- |
| `sh tests/release.sh` | 31 checks ok, 0 failed (C1–C5) |
| `sh tests/offline.sh` | probe blocked; 29 + 54 + 22 + 19 + 11 + 13 passed; release suite 31 ok; exit 0 |
| `release/check.sh --branch HEAD` | `release-check: 0 open, 8 accepted, 147 to rewrite`, exit 0 (before the commit of the 011 work; 148 commits after it) |
| Trial rewrite (T017) | see below |

**Rule refinement found on SpecForge itself (T016):** the first run reported the
contract's sample output line, `/Users/a…/`, as a personal path. That text is the check's
own redacted form. The `path` rule now also skips names that contain `…`, which covers both
`…` and redacted output. The test suite still passes.

## Scan findings and decisions (FR-008, SC-003)

| Finding | Where | Decision |
| --- | --- | --- |
| `path` `specs/007-waiting-agents/tasks.md:441` (the maintainer's home path) | file | **Rewritten**: the line now reads `/Users/…/Munka/sf-dogfood`. |
| `path` `specs/007-waiting-agents/tasks.md` | history | **Accepted**: history copy only; the handle is public. |
| `path` `specs/011-…/quickstart.md:20` and `tasks.md:71` (the synthetic test user `alice`) | file | **Rewritten** to `/Users/<name>/…` (analysis I4). |
| `path` `specs/011-…/quickstart.md` and `tasks.md` | history (`d8ffefa`) | **Accepted** by the maintainer: synthetic test user, history copy only. |
| `prompt` `CONSTITUTION_PROMPT.md`, `FEATURE_001_SPECIFY_PROMPT.md` | file | **Accepted** by the maintainer (2026-12-10): kept, they show how the project started. |
| `third-party` `.specify/`, `.claude/skills/`, `.agents/skills/` | file | **Accepted**: Spec Kit 1.4.0, MIT, listed in `THIRD_PARTY.md` and `NOTICE`. |
| `author`, 147 commits (148 with the 011 commit), personal address | history | **To rewrite** at publication (`release/rewrite.sh`); cannot be accepted. |
| `secret`, `email`, `artefact` | files and history | **None found.** |

Every decision is also a line in `release/accepted.txt`.

## Trial rewrite on SpecForge (T017, SC-004, SC-005)

- The maintainer chose the placeholder address `0+trial@users.noreply.github.com`; their
  real no-reply address is needed only on publication day.
- The 011 work was committed first (`f04b74d`), at the maintainer's request, so the trial
  covers it.
- `release/rewrite.sh --branch 011-sharing-in-gitlab-as-open-source . <scratch>/sf-rewrite-trial "Ancsin Gábor" 0+trial@users.noreply.github.com`
  printed `rewrite: 148 commits, tree 8626c8c unchanged, authors -> 0+trial@users.noreply.github.com` (exit 0).
- `release/check.sh --repo <scratch>/sf-rewrite-trial --branch main --published --author-email 0+trial@users.noreply.github.com`
  printed `release-check: 0 open, 8 accepted, 0 to rewrite` (exit 0).
- The real repository's refs, `HEAD` and branch were byte-identical before and after.
  `git remote -v` printed nothing. The trial copy was deleted.

## Licence check

`LICENSE` was downloaded from https://www.apache.org/licenses/LICENSE-2.0.txt on
2026-12-10, unchanged. SHA-256:
`cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`, the canonical
Apache-2.0 text.

## Requirement map

| ID | Check |
| --- | --- |
| FR-001 | `LICENSE` (hash above); README "Licence" section |
| FR-002 | `LICENSE`, `NOTICE` (copyright holder); README states Apache-2.0 |
| FR-003 | `THIRD_PARTY.md` lists the Spec Kit paths and the MIT text; the `third-party` rule; T016 decisions |
| FR-004 | README sections: what it is, Features, Requirements (tested versions), Install, Usage (commands and keys from `dashboard.lua` and `reader.lua`), Status, Licence; C5 |
| FR-005 | `CONTRIBUTING.md` (issues, pull requests, Spec Kit slices, `tests/offline.sh`, Apache-2.0 section 5) |
| FR-006 | README last line ("not affiliated with or endorsed by Herdr or Spec Kit"); manual reading |
| FR-007 | C1 (secret in file, e-mail, path, deleted secret in history; untracked and ignored files skipped; redaction; self-check), T016 |
| FR-008 | C2 (accepted file; secret and e-mail lines refused); the table above |
| FR-009 | C3, C4, T017 |
| FR-010 | `docs/releasing.md` (steps 6 and 7 marked [approve]) |
| FR-011 | T017 and T020: no remote; nothing pushed |
| FR-012 | `VISION.md` delivery sequence: 011 and 012 Herdr Gallery Mod (numbered at the maintainer's request, 2026-12-10); Evidence Hooks renumbered to 013 |
| SC-001 | C5 (automated part); manual timing below |
| SC-002 | C1 |
| SC-003 | T016: 0 open, every finding recorded above |
| SC-004 | C3; T017 |
| SC-005 | T017, T020 |

## Manual checks for the maintainer

- **SC-001 timing:** someone new follows the README from a clean Neovim config to an open
  dashboard. Minutes: ____ (left for the maintainer).
- **Documents:** read the README and `CONTRIBUTING.md` against FR-004 to FR-006.

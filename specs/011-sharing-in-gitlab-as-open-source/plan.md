# Implementation Plan: Open-Source Release Readiness

**Feature** 011-sharing-in-gitlab-as-open-source · **Date** 2026-12-09 · [Specification](spec.md)

## Summary

This slice gets SpecForge ready to publish on GitHub under Apache-2.0. It does not publish
anything, and the plugin's behaviour does not change.

- **Licence and documents:**
  - `LICENSE` (Apache-2.0), plus `NOTICE` and `THIRD_PARTY.md`, which name the MIT
    Spec Kit files (R1, R2);
  - an English `README.md` and a `CONTRIBUTING.md` (FR-004 to FR-006, R7).
- **Release check (`release/check.sh`):**
  - gitleaks scans the files and `main`'s history for secrets (R3);
  - git-only rules cover e-mail addresses, personal paths, artefacts, prompt files,
    third-party content and commit authors (R4);
  - decisions are recorded in `release/accepted.txt`, and a secret can never be accepted
    (R5).
- **Trial rewrite (`release/rewrite.sh`):** it rewrites every commit's author to the GitHub
  no-reply address in a fresh clone, then checks that the tree is unchanged and the source
  is untouched (R6).
- **Publication checklist (`docs/releasing.md`):** the publication-day steps, with an
  approval point at each outward step.
- **Vision (FR-012):** adds the Herdr gallery mod slice and notes that gallery mods run in
  the Herdr *app*, while SpecForge uses the Herdr *TUI* (R8).
- **Applying the scan decisions:** shorten the one personal path in
  `specs/007-waiting-agents/tasks.md`, and accept the Spec Kit files, the prompt files and
  the history copies.

## Technical Context

| Topic | Design |
| --- | --- |
| Language and platform | POSIX `sh` on macOS for the release tools. Lua and Neovim 0.12.2 are unchanged. |
| Dependencies | `git` 2.54 (`filter-branch`, `grep`, `log`). `gitleaks` 8.30.1 is used only by the maintainer at release time (R3). No plugin dependency. |
| Storage | `release/accepted.txt` (committed). There is no runtime state. |
| Testing | New `tests/release.sh` (C1 to C5), also run from `tests/offline.sh`. Plus manual checks ([validation guide](quickstart.md)). |
| Target | The maintainer's machine. GitHub is used only on publication day, after the mod slice. |
| Performance | The check takes a few seconds on about 150 commits (gitleaks trial: 0.35 s). |
| Constraints | No network, no remote, no push (FR-011). The personal address is never written to a committed file. |

## Constitution Check

Constitution v2.0.0.

| Principle | Before research | After design |
| --- | --- | --- |
| I — artifact integrity | Pass | Specs are published unchanged except one personal path in 007's tasks, which is shortened. The meaning is kept and the edit is recorded. |
| II — local-first | Pass | All tools run locally and offline. |
| III — deterministic coordination | N/A | No coordinator change. |
| IV — bounded autonomy | Pass | Nothing outward-facing is scripted. The publication steps each need the maintainer's explicit approval (FR-010, FR-011). |
| V — isolation and security | Pass | The check excludes secrets and personal data from the future upload. Tests use scratch repositories and synthetic data. The rewrite works only on a fresh clone. Findings are printed redacted. |
| VI — evidence-based completion | Pass | C1 to C5 and the manual checks cover every FR and SC. At most two reviews. |
| VII — replaceable integrations | Pass | gitleaks is a release-time tool outside the plugin core, and its justification is recorded in R3. No core dependency is added. |
| VIII — incremental delivery | Pass | Two small scripts, plain documents and no abstractions. Dogfooded by running the check and the trial on SpecForge itself. |

There are no violations, so Complexity Tracking is omitted.

## Project Structure

### Documentation

[Research](research.md) · [Data model](data-model.md) · [Release tools contract](contracts/release-tools.md) · [Validation guide](quickstart.md)

### Repository files (root)

- **`LICENSE`** (new): the Apache License 2.0 text, verbatim.
- **`NOTICE`** (new): the copyright line, plus a line on Spec Kit (MIT).
- **`THIRD_PARTY.md`** (new): the Spec Kit paths and the MIT licence text.
- **`README.md`** (new):
  - what SpecForge does;
  - prerequisites with tested versions;
  - install (lazy.nvim with an `<owner>/<repo>` placeholder, or a manual `packpath`
    install);
  - commands and keys;
  - status;
  - licence;
  - a "not affiliated with Herdr or Spec Kit" line.
- **`CONTRIBUTING.md`** (new): issues, pull requests, the Spec Kit workflow, and that
  contributions are made under Apache-2.0.
- **`release/check.sh`** and **`release/rewrite.sh`** (new): see the
  [contract](contracts/release-tools.md).
- **`release/accepted.txt`** (new): the maintainer's decisions (R5).
- **`docs/releasing.md`** (new), in order:
  1. wait for the mod slice to be accepted;
  2. `release/check.sh`, which must report 0 open findings;
  3. get the no-reply address;
  4. run `release/rewrite.sh` into a fresh directory;
  5. run `release/check.sh --published` on the copy;
  6. fill in the README's `<owner>/<repo>` in the copy;
  7. **[approve]** create the public GitHub repository, with description and topics
     (`neovim`, `neovim-plugin`, `spec-kit`, `herdr`, plus `herdr-mod` once the mod is
     there);
  8. **[approve]** add the remote and push `main` from the copy;
  9. re-sync local clones and worktrees to the published history, and set
     `user.email` to the no-reply address;
  10. announce in Herdr's Discord.
- **`tests/release.sh`** (new), and **`tests/offline.sh`** gains a line to run it.
- **`VISION.md`**: two delivery-sequence lines (R9).
- **`specs/007-waiting-agents/tasks.md:441`**: `/Users/<handle>/…` becomes `/Users/…/` (research R4).

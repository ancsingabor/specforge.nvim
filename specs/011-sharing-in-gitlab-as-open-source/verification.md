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

## Independent Review 1

**Reviewer:** an independent agent. It judged only against the 011 documents, the
constitution and the code, ran scratch repositories with git configuration isolated and
synthetic authors, used no network, and left the repository unchanged.

**State reviewed:** `96f04d8`, clean tree. `tests/release.sh` 31 ok; `tests/offline.sh`
exit 0 (29 + 54 + 22 + 19 + 11 + 13, release 31); `release/check.sh --branch HEAD`
`0 open, 8 accepted, 149 to rewrite`. On the real history it also checked merge
resolutions (`--remerge-diff`), gitleaks over merges and over all commit messages: nothing
private, so today's 0 open was correct and the defects below were latent.

**Requirements:** FR-001 to FR-006, FR-008, FR-009, FR-011, FR-012 and SC-002 to SC-005
met. FR-007 partly met (B1, B2, S1, S3, S4). FR-010 partly met (S5). SC-001: the automated
part passes; the manual timing is still open (N4).

**Findings:**
- **B1:** content added in a merge commit was never scanned (`git log -p` and gitleaks show
  no merge diff).
- **B2:** secrets in commit messages were not scanned.
- **S1:** history scanning failed open on git errors (a tracked file named `main` made
  every `git log` ambiguous, and the check still said 0 open).
- **S2:** an in-repository `.gitleaks.toml`, `.gitleaksignore` or `gitleaks:allow` comment
  could silently allow a secret.
- **S3:** binary files and files marked `-diff` were not scanned for e-mails or paths.
- **S4:** the path rule needed a trailing `/`, and messages were not scanned for paths.
- **S5:** `docs/releasing.md` steps 9 (destructive) and 10 (outward) had no [approve];
  the README commit of step 5 was never checked.
- **L1:** an added line starting with `++ ` was taken as a file header. **L2:** a file
  renamed to an artefact name was missed. **L3:** file names with `:`, a space or a tab are
  misparsed (fails closed). **L4:** accepted lines are coarse (`email (message)` hides every
  message e-mail). **L5:** `rewrite.sh` accepted an address with a personal address before
  the no-reply suffix. **L6:** `rewrite.sh` accepted a destination inside the source.
  **L7:** the artefact list was narrow.
- **N1:** `rewrite.sh` refuses `--branch HEAD`. **N2:** the file rules read the working
  tree, so step 1 must run in a checkout of `main`. **N3:** `THIRD_PARTY.md` listed the
  untracked `.specify/feature.json`. **N4:** SC-001 timing blank.

**Recommendation:** accept after fixes.

**Merge with main (2026-12-14):** main with 012 (SpecForge Mod for the Herdr App) was merged
into this branch as `53af892`. Conflicts in `.gitignore` and `tests/offline.sh` kept both
sides; `VISION.md` keeps the 011 line and main's 012 "(done)" line. The merge added 012's
binary `herdr-app/preview.png`, which S3 is about.

**Fixes after Review 1** (2026-12-14, at the maintainer's go-ahead: B1, B2, S1–S5, L1, L2,
L5, L6, L7, N1–N3 fixed; L3 accepted because it fails closed; L4 accepted except that an
`email (message)` line is now refused):
- **B1:** gitleaks gets `--log-opts "-m …"`, and the own history rules use `git log -p -m`
  and `-m` for added files, so each merge's changes are scanned.
- **B2:** the commit messages go through `gitleaks stdin`; a finding is reported as
  `secret history (message)@<commit>`.
- **S1:** every git call writes to a file and stops the check with exit 2 on error; the
  branch is passed as `--end-of-options <branch> --`; `git grep` errors are no longer
  discarded.
- **S2:** gitleaks runs with the fixed `release/gitleaks.toml` (default rules only),
  `--ignore-gitleaks-allow`, an empty ignore file, and `GITLEAKS_CONFIG*` unset.
- **S3:** `git grep -a --no-textconv` and `git log --text`; the check runs in the C locale
  so binary content is matched byte-wise.
- **S4:** the path rule no longer needs a trailing `/`; commit messages are scanned for
  paths.
- **S5:** steps 9 and 10 are [approve]; step 5 re-runs step 4. **N1, N2:** stated in
  `docs/releasing.md` and in `rewrite.sh`'s header.
- **L1:** file headers are read only between `diff --git` and the first hunk; a trailing tab
  is stripped. **L2:** `--no-renames` on the added-files log. **L5:** the address must be
  `[<id>+]<handle>@users.noreply.github.com`. **L6:** a destination inside the source
  checkout or its Git folder is refused. **L7:** `*.swo`, `*~`, `Session.vim`,
  `.netrwhist`, `Thumbs.db`, `.idea/` and `.vscode/` added. **N3:** removed from the list.
- **Tests:** new case C6 (merge-added secret and e-mail, message secret and path, a
  repository allowlist, a `-diff` file, a binary file with a slash-less path, a file named
  `main`, a refused `email (message)` line) and two C4 checks (L5, L6).
- **Runs:** `tests/offline.sh` exit 0, deny profile active: 29 + 54 + 26 + 20 + 11 + 13
  passed, release suite 44 ok. `release/check.sh --branch HEAD`: `0 open, 8 accepted,
  159 to rewrite` (the 012 content, including `preview.png`, adds no finding).

## Independent Review 2

**Reviewer:** an independent agent doing a confirmation-only review (constitution VI). It
checked the Review 1 fixes (`53af892..0be4e96`) with scratch reproductions of every Review 1
defect, used no network, and left the repository unchanged.

**State reviewed:** `0be4e96`, clean tree. `tests/release.sh` 44 ok; `tests/offline.sh`
exit 0 (29 + 54 + 26 + 20 + 11 + 13, release 44); `release/check.sh --branch HEAD`
`0 open, 8 accepted, 160 to rewrite`.

**Fixes:** B1, B2, S1–S5, L1, L2, L4 (part), L5, L6, L7 and N1–N3 confirmed. S2 held even
with `gitleaks:allow`, an allow-everything `.gitleaks.toml`, a `.gitleaksignore` and
`GITLEAKS_CONFIG` combined. S1 fails closed on a missing object (exit 2). L5 also refuses
`…@users.noreply.github.com.evil.org`.

**Regressions:** none. No raw secret, e-mail or full user name in any output (including the
message scan and the C locale). Exit codes and published mode as specified. A rewrite from a
linked worktree with `--branch` works, and the published check of that copy is 0 open. No
finding under `herdr-app/`, including `preview.png`.

**New finding:** **R-L1** (low, from the B2 fix): gitleaks `stdin` reports an empty `File`,
and `read` with a tab `IFS` dropped the empty field, so a message secret printed as
`(message)@` without its commit. It was still open and redacted.

**Recommendation:** accept.

**Fix after Review 2:** R-L1 fixed in passing: `gl_parse` prints `-` for an empty field. The
C6 check now requires the commit id (`(message)@<7 hex>`). `tests/offline.sh` exit 0:
29 + 54 + 26 + 20 + 11 + 13 passed, release 44 ok.

## Acceptance

**Accepted** by the maintainer on 2026-12-14, after Review 1 (fixes in `0be4e96`) and
Review 2 (verdict accept; R-L1 fixed in `00db17b`). The final tested state is the commit
that records this decision. These limitations and notes are approved:
- L3 (file names with `:`, a space or a tab are misparsed; the finding stays open) and L4
  (accepted lines cover a kind and path, except that `email (message)` is refused).
- The SC-001 manual timing is still blank; it can be filled in at publication.
- Publication itself is not part of this slice (FR-011). It follows `docs/releasing.md`,
  now that 012 is accepted.

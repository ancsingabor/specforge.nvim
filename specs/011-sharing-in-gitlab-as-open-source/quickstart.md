# Validation Guide: Open-Source Release Readiness

**Feature** 011 · [Specification](spec.md) · [Release tools contract](contracts/release-tools.md)

## Prerequisites

You need `git`, `nvim` (0.12.2), `gitleaks` (8.30.x) and macOS. The automated parts need
no network.

## Automated: `tests/release.sh`

```
sh tests/release.sh
```

Every case runs in a temporary directory with its own scratch repositories.

| Case | Proves |
| --- | --- |
| C1 planted findings | A scratch repository with a fake API key (current file), a personal e-mail, a personal home path (`/Users/<name>/`, built at run time), and a key that was committed and then deleted. `check.sh` reports all four with exit 1 (SC-002). |
| C2 accepted | Accepting the path finding removes it from `open`. An accepted `secret` line gives exit 2. |
| C3 trial rewrite | `rewrite.sh` on a scratch repository with 3 commits by a personal address: every address in the copy is the no-reply address, the tip tree is equal, and the source refs are unchanged (SC-004). `check.sh --published` on the copy gives exit 0. |
| C4 guards | `rewrite.sh` refuses an existing destination and a non-no-reply address. |
| C5 install | A clean, isolated Neovim with the repository on `runtimepath` (README manual install). `:SpecForge` opens the dashboard (US1-2). |

The test also runs in `tests/offline.sh`, under the existing network-deny sandbox.

## On SpecForge itself

1. `release/check.sh` on this repository prints `0 open` once the R4 decisions are applied.
   The authors show as `to rewrite` (SC-003).
2. `release/rewrite.sh . "$TMPDIR/sf-rewrite-trial" "Ancsin Gábor" <no-reply address>`
   ends with `tree … unchanged`. Then run
   `release/check.sh --repo "$TMPDIR/sf-rewrite-trial" --published --author-email <address>`,
   which exits 0. Delete the trial copy afterwards.
3. `git remote -v` prints nothing (SC-005).

## Manual

- **SC-001 timing:** someone who has not set it up before follows the README from a clean
  Neovim config to an open dashboard. Record the minutes in `verification.md`.
- **Licence:** `LICENSE` is the unmodified Apache-2.0 text (compare its hash with the
  apache.org copy when online). `NOTICE` and `THIRD_PARTY.md` name Spec Kit.
- **Documents:** the README covers every FR-004 item and claims no endorsement (FR-006).
  `CONTRIBUTING.md` covers FR-005.
- **Vision:** `VISION.md` lists 011 and the Herdr gallery mod candidate (FR-012).

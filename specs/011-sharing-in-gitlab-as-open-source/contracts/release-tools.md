# Contract: Release Tools

**Feature** 011 · [Data model](../data-model.md) · [Research](../research.md)

Both tools are POSIX `sh` scripts in `release/`. They use only `git`, standard Unix tools
and, for the check, `gitleaks`. Neither one contacts the network or pushes anything.

## `release/check.sh`

```
release/check.sh [--candidate | --published --author-email <addr>] [--repo <dir>] [--branch <name>]
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--candidate` | on | Pre-publication mode. Authors are reported as `to-rewrite`. |
| `--published --author-email A` | — | Post-rewrite mode. Every author and committer address must equal `A`. |
| `--repo` | the repository containing the script | Repository to scan |
| `--branch` | `main` | History scope: commits reachable from this branch. Files are always the working tree's tracked files (data model) |

**Output** (stdout), one line per finding, then the summary:

```
open      path         file     specs/x.md:12        /Users/a…/
accepted  third-party  file     .specify/            (Spec Kit, MIT)
to-rewrite author      history  139 commits          g…@gmail.com
release-check: 1 open, 1 accepted, 139 to rewrite
```

- Secrets and e-mail addresses are always redacted (R3, data model).
- Exit codes follow the data model: 0 clean, 1 open findings or author mismatch, 2 error.
- The accepted file is read from `<repo>/release/accepted.txt` (it may be missing).

## `release/rewrite.sh`

```
release/rewrite.sh [--branch <name>] <source-repo> <dest-dir> <author-name> <author-email>
```

- `--branch` (default `main`) selects the source branch. In the copy it is always named `main`.

- `<dest-dir>` MUST NOT exist. The script refuses with exit 2 otherwise.
- `<author-email>` MUST end in `@users.noreply.github.com`. The script refuses with exit 2
  otherwise, which prevents rewriting to a personal address by mistake.
- It clones the selected branch of the source (as `main`) into `<dest-dir>` without hard links, rewrites author and
  committer of every commit, drops `refs/original` and the `origin` remote, and sets
  `user.name` and `user.email` in `<dest-dir>`.
- Post-checks: equal commit count, equal tip tree hash, and every address equals
  `<author-email>`. On failure it exits 1 and leaves `<dest-dir>` in place for inspection.
- It never writes to `<source-repo>`. The test compares the source's refs and `HEAD`
  before and after.
- It prints `rewrite: <n> commits, tree <hash> unchanged, authors -> <email>`.

## Out of contract

Creating the GitHub repository, adding a remote, pushing, and setting topics are manual
publication steps in `docs/releasing.md`. They are not scripted in this slice (FR-011).

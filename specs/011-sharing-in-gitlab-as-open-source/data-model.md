# Data Model: Open-Source Release Readiness

**Feature** 011 · [Specification](spec.md) · [Research](research.md)

There is no runtime data. These are the records that the release tooling reads and writes.

## Release candidate

Two parts, which the release check scans differently:

- **Files:** the tracked files of the scanned repository's working tree (`git ls-files`),
  including uncommitted edits to them. Untracked and ignored files (`nvim.log`,
  `.DS_Store`) are never published and are never reported.
- **History:** every commit reachable from the branch to be published (`--branch`,
  default `main`; before 011 is merged, the 011 branch).

`release/accepted.txt` is read from the working tree. The release check never writes to the
repository.

## Scan finding

| Field | Values | Notes |
| --- | --- | --- |
| `kind` | `secret`, `email`, `path`, `artefact`, `prompt`, `third-party`, `author` | R3, R4 |
| `where` | `file` or `history` | |
| `path` | repository-relative path | For `author` the path is empty. Commit counts are reported instead. |
| `location` | `line` for files; abbreviated commit id for history | Shown only |
| `status` | `open`, `accepted`, `to-rewrite` | `to-rewrite` applies only to `author` in candidate mode |

- Matched text is **redacted** in the output: secrets fully, e-mail local parts partly.
- A finding is `accepted` if `release/accepted.txt` has a line with the same `kind` and
  `path`.

## Accepted-findings file (`release/accepted.txt`)

```
# kind  path  # reason
third-party .specify/  # Spec Kit 1.4.0, MIT; see THIRD_PARTY.md
prompt CONSTITUTION_PROMPT.md  # maintainer keeps the origin prompts
path specs/007-waiting-agents/tasks.md  # history copy only; handle is public
```

- A path ending in `/` covers everything under it.
- `secret` and `author` lines are **rejected**: the check exits 2 with "cannot accept
  <kind>". A secret must be removed (and rotated), and authors are rewritten.
- The file MUST NOT contain personal e-mail addresses or home paths with a real user name. The check runs its own `email`
  rule over this file as well.

## Check result

- Exit 0 when every finding is accepted or `to-rewrite`.
- Exit 1 when any finding is `open`, or (in `--published` mode) any author address differs.
- Exit 2 on usage or tool errors (gitleaks missing, not a git repository, invalid accepted line).
- The summary line reads `release-check: <open> open, <accepted> accepted, <n> to rewrite`.

## Publication checklist

The ordered steps in `docs/releasing.md`. Each step has an approval marker (`[approve]`) wherever it
acts outward. State lives only in the maintainer's head and the verification record.
SpecForge does not track it.

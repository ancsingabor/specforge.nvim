# Data Model: Find the Project from the Focused Pane's Folder

As in [014](../014-specforge-as-tui-plugin/data-model.md), the plugin re-reads Herdr and Git on every key press. This slice adds no stored data. Only what changes is listed here.

## Root candidate (derived, per key press)

| Field | Source | Rule |
| --- | --- | --- |
| `folder` | One of four places, in order (contract step 3): the workspace's worktree record, `workspace_cwd`, the focused pane's snapshot `foreground_cwd`, `focused_pane_cwd` | Untrusted. Resolved with `realpath`. Unresolvable means skipped (reason `missing`). |
| `source` | `workspace` for the first two, `pane` for the last two | Logged with the root (FR-008) |
| `root` | The worktree record's `repo_root` itself, or the parent of `git rev-parse --git-common-dir` in `folder` | No root means skipped (reason `not in Git`). A linked worktree gives its main checkout (as 014). |

The first candidate with a root wins. A candidate with the same resolved folder as an earlier one is not tried again.

## Project (changed)

| Field | Change |
| --- | --- |
| `root` | Now from the first root candidate, not only from the workspace |
| `source` | New: the winning candidate's source |
| `start folder` | New: for an unregistered repository, the winning candidate's `folder`, where the new tab starts (FR-004). A registered project still starts in `root`. |

## Stop message (transient)

| Field | Rule |
| --- | --- |
| `text` | One line of plain English, at most about 120 characters. It may contain a folder path. |
| Delivery | A Herdr notification, then the message popup. Both results are logged. |

### Message popup lifecycle

```
(none) ──stop with a message──▶ shown ──any key──▶ (none)
                     │
                     └── Herdr answers ui_busy ──▶ not shown (logged)
```

There is at most one popup in the Herdr session (a Herdr rule). It is not a pane: it has no ID, is not in the snapshot, and is not persisted.

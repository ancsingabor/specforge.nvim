# Dashboard changes: feature workspaces

These are changes to the dashboard from Features 001 and 004. Everything not listed here stays the same.

## Keys

| Key | Row | Action |
| --- | --- | --- |
| `n` | a project, or a feature in it | **New feature** (FR-001). Asks for a short name, then shows the confirmation. |
| `w` | a feature | **Open in workspace** (FR-006). Focus only if the feature's workspace is complete. Otherwise confirm the missing steps, then do them. |
| `A` | a feature with a workspace | **Start agent** (FR-007). Shown only when an agent is configured. |
| `X` | a feature with a workspace | **Close workspace** (FR-008). Runs the checks, then asks the developer to type the feature name. |

All four are unavailable while Herdr is not `live`. Each then says: `Feature workspaces need Herdr: <Herdr line>` (FR-013). A project that is not a Git repository says `Not a Git repository`.

**Hint line:** `[j/k] move  [Enter] expand/open  [n] new feature  [w] workspace  [A] agent  [X] close ws  [f] focus agent  [a] add  [d] discover  [r] refresh  [x] remove  [v] vocabulary  [q] close`

## Confirmation (`n`)

Shown with `vim.ui.select`, so it works with any UI plug-in and in tests:

```text
Start feature 005-export-csv in specforge?
  Branch    005-export-csv (new, from main)
  Worktree  /Users/me/Munka/specforge.worktrees/005-export-csv
  Workspace one new Herdr workspace, labelled 005-export-csv
  Agent     codex                      (only when configured)
> Start
  Start with agent                     (only when configured)
  Change base…
  Cancel
```

`Change base…` asks for a local branch name, and the dialog is shown again. Escape cancels. Nothing is created before `Start` (US1 scenario 4).

When the action finishes:
- **Success:** the message is `Started 005-export-csv. Next step copied: /speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/005-export-csv <describe the feature>`.
- **Partial result:** the message is `005-export-csv: created branch, worktree; FAILED label: <reason>. Press w on the feature to finish.`

## Lines

Under an expanded feature, a new `Workspace` row comes before the agent rows:

```text
        Workspace w2 "005-export-csv" · ~/Munka/specforge.worktrees/005-export-csv · complete
        Workspace — missing: workspace, label (press w)
        Workspace — none (press w to open one)
        Workspace w2 · complete · ⚠ Spec Kit current feature is specs/006-other, not specs/005-export-csv
        Workspace w2 · complete · ⚠ label "999-other" does not match branch 005-export-csv
```

A reserved feature in a new worktree's entry:

```text
    ▸ 005-export-csv  not specified yet · agents: 1 working
```

For rows that come from the main checkout's features, the workspace status refers to the feature's own worktree, wherever that is. The row is computed only while Herdr is live; otherwise it reads `Workspace: not observed (<Herdr line>)`.

## Rules

- Git is read when the dashboard refreshes (`r`, opening, and after each action): once per repository for branches and worktrees, and `git status` only in the close checks. Reading is limited to registered checkouts (constitution V).
- After every action, the dashboard re-reads Git, the registry and the snapshot, and keeps the cursor on the same feature.
- Names from Git (branches, paths) and Herdr (labels) are sanitized as in 004 R10 before they are shown.

# Dashboard and inbox view contract (slice 006)

These are changes to the dashboard of Features 001, 004 and 005, and a new inbox view ([research](../research.md) R10). Untrusted text (agent names, questions, context) is always sanitized before display.

## Dashboard

**Inbox section:** shown at the top, above the projects, only while Herdr is live and at least one agent is blocked.

```text
Inbox (2)
  ! claude · 006-inbox · 4m · Do you want to proceed with git push origin…
  ! codex-1 · feature unknown · 40s · (question could not be read)
```

- **Lines:** each line is cut to the window width. Skipped items come last, with `~` instead of `!`.
- **Herdr unavailable:** the section is replaced by Feature 004's Herdr line (FR-014).

**New keys:**

| Key | Where | Action |
| --- | --- | --- |
| `<CR>` | Inbox line | Open the inbox view on that item |
| `i` | Anywhere | Open the inbox view |
| `L` | Project or feature row | Open the audit trail filtered to it |
| `L` | Anywhere else | Open the audit trail, unfiltered |

The keys `j`, `k`, `f`, `n`, `w`, `A`, `X`, `a`, `d`, `r`, `x`, `v` and `q` are unchanged.

## Where the views open

The inbox view and the audit view open in a horizontal split **below** the dashboard window. They never open in the dashboard's own window, because the dashboard buffer is wiped when hidden, and wiping it stops the Herdr connection that feeds the inbox (Feature 004). If a view is already open, it is reused. Closing the dashboard also closes both views. Closing a view leaves the dashboard open.

## Inbox view (`specforge://inbox`)

The list is at the top. The selected item's details are below it:

```text
Inbox — 2 waiting                                    (i: refresh · L: audit · q: close)
> ! claude · specforge / 006-inbox · 4m
  ! codex-1 · feature unknown · 40s
────────────────────────────────────────────
Question (reported by the agent, adapter: claude)
  Do you want to proceed?
  Bash command: git push origin 006-inbox
Choices
  1  Yes
  2  Yes, and don't ask again for git push commands
  3  No, and tell Claude what to do differently
Keys: 1–3 answer · t text · s skip · f open pane
Recent output (not stored)
  …40 lines, sanitized…
```

**Keys:**

| Key | Action |
| --- | --- |
| `j`, `k` | Select an item |
| `1`–`9` | Pick that choice, then confirm |
| `t` | Free text (one-line input), then confirm. Only when the adapter allows it. |
| `s` | Skip the item, or unskip a skipped one |
| `f` | Open the item's pane (Feature 004 `pane.focus`) |
| `L` | Open the audit trail |
| `q` | Close |

**Confirmation:** `vim.ui.select({'Send', 'Cancel'})` with the prompt `Send to <agent>: <answer>?`. The prompt is cut from the left so that the answer stays visible, following the 005 LazyVim lesson. Anything other than `Send` sends nothing and records nothing.

**Notices:** shown on the item and with `vim.notify`:
- `Not sent: the question changed.`
- `Not sent: <agent> is no longer waiting.`
- `Not sent: <agent> was replaced.`
- `Not sent: could not write the audit trail (<reason>).`
- `Sent. Waiting for <agent>…`
- `<agent> may not have taken the answer — press f to open its pane.`
- `Send failed: <reason>.`

**Not understood:** an item whose parse was not understood shows `(question could not be read — press f to answer in the pane)`. In that case `1`–`9` and `t` do nothing except show that message.

## Audit view (`specforge://audit`)

- **Rows:** one row per entry, newest first: `2026-12-03 14:02  specforge / 006-inbox  claude  "Do you want to proceed?…" → "1 Yes"  confirmed`.
- **Filter:** the header shows the active filter (`all`, a project, or a project and feature). `p` cycles through projects, `a` shows all, and `q` closes.
- **Unreadable lines:** shown as a count in the header.
- **Read-only:** the view never edits the files.

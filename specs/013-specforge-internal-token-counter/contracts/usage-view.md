# Usage view, header line and clearing (Feature 013)

## Opening

| Where | How |
| --- | --- |
| Anywhere | `:SpecForgeUsage` |
| Dashboard | `U`; it is also listed in the key hints and in the `?` legend |

The view is the read-only scratch buffer `specforge://usage`, opened in the current window like the audit view.

## Layout

```text
SpecForge model calls: SpecForge's own calls only (brief, explanations, judge), not coding agents
r refresh · C clear all records · q close

Today  (2026-12-14)
  calls 12 (10 succeeded, 1 timed out, 1 failed, 0 cancelled)
  tokens  in 41,230 · out 5,118 · cache read 120,400 · cache write 8,192 · unknown: 2 calls
  by kind      calls   in        out      cache read  cache write  unknown
    brief         3    30,100    2,900    100,000     8,192        0
    word          6     8,000    1,500     20,400     0            1
    passage       1     3,130      718          0     0            0
    judge         2       610       95          —     —            1
  by project
    specforge     9    …
    no project    3    …

Last 7 days  (2026-12-08 – 2026-12-14)
  …
All time  (since 2026-11-30)
  …
```

**Rules:**
- A row with no calls in a period is left out. A period with no calls says `no calls`.
- `unknown` counts calls with at least one unknown count. Where it is above 0, the period's tokens line ends with `unknown: N calls` (FR-009).
- A token figure that no call in its group reported shows `—`, never `0` (SC-003, [data model](../data-model.md#usage-totals-computed-not-stored)). In the example, neither judge call reported cache counts.
- Two projects with the same folder name are each shown with their full path.
- When there are no records at all, the view says only: `No SpecForge model calls have been recorded yet.`
- When unreadable lines were skipped, a last line says: `N records could not be read and are not counted.`
- When the file exists but cannot be opened or read, the view shows `Usage records could not be read: <reason>` above whatever was read before. It never raises.

## Header line (dashboard)

One line under the Herdr line:

```text
SpecForge model calls today: 12 · in 41,230 · out 5,118 · 2 with unknown tokens
SpecForge model calls today: 2 · in — · out — · 2 with unknown tokens
SpecForge model calls today: none
SpecForge model calls today: unavailable
```

- `—` means no call today reported that count (SC-003).
- `unavailable` appears when reading or totalling fails. The dashboard still draws.

The `… with unknown tokens` part appears only when the count is above 0. The figures equal the view's "Today" figures. The dashboard redraws after a record is written while it is open.

## Clearing (`C` in the view)

- **Prompt:** `Delete all N usage records? This cannot be undone. Type clear:`
- **Exactly `clear`:** the usage file is deleted, the cache is reset, and the view and header show no usage.
- **Anything else or Escape:** nothing changes, and the message is `Usage records kept.`

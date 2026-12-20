# Data Model: Projects Stay in Sync Across Tabs

**Feature** 016-projects-sync-across-tabs · [Specification](spec.md) · [Research](research.md)

All state is in memory, per Neovim. Nothing new is written to disk.

## Registry (unchanged, on disk)

A folder `stdpath('state')/specforge/projects/` of records `<sha256(path)>.json` = `{ "schema_version": 1, "path": "/abs/checkout" }`. Written by temporary file and `rename`, removed by `unlink`. `registry.list()` returns `entries` (sorted by path) and `errors` (invalid records). Unchanged by this slice.

## Registry watch (new, `registry.lua`)

| Field | Meaning |
| --- | --- |
| `handle` | The `uv` fs_event handle, or nil when there are no subscribers or it failed |
| `target` | The folder actually watched: the registry folder, or an ancestor while it is missing |
| `subs` | id → callback |
| `timer` | The debounce timer (1000 ms, trailing) |
| `failed_logged` | true once a failure was logged (FR-013: log once) |

**States:** `idle` (no subscribers) → `watching(registry)` or `watching(ancestor)` → back to `idle` when the last subscriber leaves. On every event and on `rewatch()`, the watch moves to the nearest existing folder whenever that changed (Review 1 L2), so `watching(ancestor)` reaches `watching(registry)` once the folder appears, and notifies subscribers. Any handle error → `failed` (handle closed, logged once). The next `watch()` call or `registry.rewatch()` (called by a shown-again refresh) tries again.

**Rules:** every event restarts the timer. When the timer fires, each subscriber is called once, on the main loop, with no arguments. Subscribers re-read with `list()` themselves.

## Registry view (existing, extended use)

- **Dashboard:** `S.members` (path → true), `S.order` (sorted paths), `S.registry_errors`. Replaced as a whole by `reload_membership()`.
- **Background watcher:** `W.order`.

**Change set** of a re-read, computed against the view before it: `added` = in the new list but not in the view; `removed` = in the view but not in the new list. When both are empty, a `registry` refresh does nothing more. Removed paths lose their `S.projects`, `S.repos` and expanded state (`W.obs`, `W.repos` in the watcher).

## Refresh request (new, `dashboard.lua`)

| Field | Meaning |
| --- | --- |
| `kind` | `registry` (from the watch) or `full` (`r`, shown again) |
| `running` | the kind running now, or nil |
| `again` | the strongest kind asked for while one runs (`full` > `registry`), or nil |
| `last_full` | `uv.now()` when the last `full` refresh finished, for the 10 s shown-again cool-down |

**Rules (FR-012):** a request while nothing runs starts at once. A request while one runs sets `again` to the stronger kind. When the running one finishes, `again`, if set, runs once. `r` always runs a `full` refresh (no cool-down). Shown-again runs one only when `uv.now() - last_full >= 10000`.

## Data age (new, derived)

| Data | Time source | Old when |
| --- | --- | --- |
| A project row | `p.obs.time` (the last good observation) | `p.refreshing` or `p.error`, while `p.obs` exists |
| The Herdr line | `S.herdr.confirmed_at` (the last good snapshot) | status `uncertain`, or `live` with `S.stale` |

`age_text(t)` with `d = os.time() - t`: `d < 60` → `just now`; `< 3600` → `N min ago`; `< 48 h` → `N h ago`; else `N d ago`. Wall-clock time, so sleep is counted.

## Stale marker (new)

The age text drawn with the `SpecForgeStale` highlight group: `observed <age>` on a project row, `last read <age>` on the Herdr line. `SpecForgeStale` is defined with `{ link = 'DiagnosticWarn', default = true }`.

## Herdr connection (existing, one addition)

`herdr.lua` connection `C`: `status` ∈ `connecting | live | uncertain | unavailable | incompatible`, `snapshot`, `confirmed_at`, `sub`, `ids`, `epoch`. New fields: `last_event` (`uv.now()` when the stream last delivered a line) and `again_check`. A refresh check `{ snapshot, last_event, epoch }` travels only with the read that `refresh()` starts: as `read(c, check)`'s second argument, or in `again_check` while another read is busy. Only that read makes the missed-event check; `lost()` and `stop()` drop a kept check. `refresh()` acts only in state `live`.

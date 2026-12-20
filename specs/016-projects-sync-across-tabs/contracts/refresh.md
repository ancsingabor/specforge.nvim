# Contract: Refresh Triggers and Internal Interfaces

**Feature** 016-projects-sync-across-tabs · [Specification](spec.md) · [Data model](../data-model.md)

This slice adds no Herdr method and no user command. It changes what `r` does, adds the automatic triggers below, and adds three internal Lua interfaces.

## User-visible behaviour

| Trigger | Registry | Project reads | Herdr snapshot | Notes |
| --- | --- | --- | --- | --- |
| `r` in the dashboard | re-read | every checkout | `herdr.refresh()` | Always runs, no cool-down (FR-006) |
| Dashboard shown again: `FocusGained` while visible in the current tab page, `BufEnter` on its buffer, `TabEnter` into a tab page showing it | re-read | every checkout | `herdr.refresh()` | At most once per 10 s (FR-001b, FR-005) |
| Registry folder changed (any process) | re-read | added checkouts only | not read | 1000 ms trailing debounce; under 5 s end to end (FR-001c, FR-002, FR-003) |
| Dashboard's own action (unchanged) | re-read | every checkout | `herdr.resync()` | As today |
| Opening the dashboard (unchanged) | re-read | every checkout | new connection | As today |

After every refresh, agents are placed again and the inbox is fed, so the judge works on the same list (FR-004).

**Display (FR-007, FR-008):**
- Project row while its read failed or is pending: `observed 17 h ago` (`SpecForgeStale`) instead of `observed 2026-12-18 16:02:53`. Otherwise unchanged.
- Herdr line while uncertain or waiting for a re-read: `… · last read 3 min ago` (`SpecForgeStale`).
- `SpecForgeStale` defaults to a link to `DiagnosticWarn` and can be overridden.

**While Herdr is absent (FR-010):** no trigger starts a Herdr subprocess or a connection attempt. `herdr.refresh()` does nothing unless the state is `live`; while `uncertain`, `unavailable` or `connecting`, the existing back-off timer stays the only connection attempt. Git and observation reads run as today (they are not Herdr).

## `registry.watch(cb) → id[, err]` and `registry.unwatch(id)`

- `cb()` is called on the main loop, with no arguments, once per debounced burst of changes in the registry folder. The callback re-reads with `registry.list()`.
- The first `watch` starts one fs_event handle; the last `unwatch` closes it and its timer.
- If the registry folder is missing, the nearest existing ancestor is watched. On every event and on `rewatch()`, the watch moves to the nearest existing folder (Review 1 L2), so it reaches the registry folder once that appears, and `cb` is called.
- On failure to start or a later handle error: one WARN notification per Neovim (`SpecForge could not watch the project registry (…); r and showing the dashboard still refresh it`), the handle is closed, and `watch` returns `id, err`: the subscription stays registered with no handle. `registry.rewatch()` retries; the dashboard calls it from a shown-again refresh.
- Never writes to the registry or creates folders.

## `herdr.refresh()`

- State `live`: open a fresh event subscription, which replaces the old stream after it starts (as on reconnect), then read one `session.snapshot`. `on_change` runs as for any read.
- Any other state (`connecting`, `uncertain`, `unavailable`, `incompatible`), or no connection: no effect. The back-off timer handles reconnecting.
- If the snapshot read **by this refresh** has agent states that differ from the held one, and no stream line arrived since `refresh()` was called, warn `Herdr events were missed; re-subscribed` once per occurrence. Event-driven reads never make this check, and a refresh makes none while an event-driven read is due or running (Review 1 L1).
- Uses only `session.snapshot` and `events.subscribe`, both in `M.ALLOWED`.

## Background watcher (`watch.lua`)

While running, it subscribes to `registry.watch()`. On a change it rebuilds `W.order`, drops removed paths' observations and Git reads, and calls `read_all()`. It unsubscribes in `stop()`.

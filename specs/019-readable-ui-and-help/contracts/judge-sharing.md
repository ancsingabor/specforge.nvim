# Contract: Where the judge runs, and its shared decisions

**Feature** 019-readable-ui-and-help · [Specification](../spec.md) · [Research R9, R10](../research.md) · [Data model](../data-model.md)

## Holder file (R9)

- Path: `stdpath('state')/specforge/judge/<sha256(project)>.holder`, next to 014's `<sha>.lock`, whose format and behaviour are unchanged.
- Written by `judgelock.acquire` when it takes or confirms the lock, and again when `HERDR_PANE_ID` is first known. It is written to a temporary file in the same folder, then renamed. Mode 0600, folder 0700.
- Content (JSON): `{ "pid": <number>, "pane_id": <string|null>, "project": <main checkout path>, "time": <epoch seconds> }`.
- Removed by `judgelock.release` together with the lock.
- A reader uses the file only when `pid` equals the lock's PID and that process is alive. Otherwise it ignores the file, and the header falls back to `in another SpecForge (PID n)`, or `not started` when there is no live lock.
- `judgelock.holder(project)` returns `{ mine = bool, pid, pane_id }`, or nil when no live lock exists. It never takes the lock.

## Header line

As in [ui.md](ui.md), under "Header: where the judge runs". It is computed from `policy.mode_for` for every registered project with the judge on, and from `judgelock.holder`. The tab name is the label of the workspace that holds `pane_id` in this Neovim's own Herdr snapshot.

Refreshed by: a `judge/` folder watch (fs_event, 200 ms debounce) while a dashboard is open, `r`, showing the tab again (016), and every render. A holder that crashes or is killed removes nothing, so no folder event comes: while a dashboard is open and any project's judge runs in another process, the header also checks every 3 s that the holder PID is alive (`judgelock.holder`, a signal-0 check, no file write), and renders again when the answer changes.

## Following the holder (R10)

**Who follows**: a Neovim whose inbox sees a finished turn (`idle` or `done`, with a new completion) of an agent placed in project P, where `mode_for(P) ~= 'off'`, `judgelock.acquire(P)` is false (held elsewhere), and the adapter did not report `waiting`.

**Follow** = `{ pane_id, completion, project, since }`, kept in memory only.

**Check** (right away, then on every change of P's audit file seen by the audit folder watch, and every 3 s on the inbox tick as a fallback):

1. `h = history_of(item)` (the agent's records, by terminal and session); `rec = h.decided[completion]`: the newest `decision` record of this turn. `rec == true` (the judge already sent) or `h.dev_replied[completion]` (someone already replied, in any tab): nothing to show; the follow ends.
2. If `rec.judge.outcome` is `proposed` or `asked`, and `inbox.on_screen(rec.question, lines)` holds on a fresh screen read, then the item is listed with `wparse = { waiting = true, question = rec.question, source = 'judge' }` and `shared = true`, and `policy.restore(item, rec)` sets its decision.
3. Otherwise the follow stays pending. Nothing is shown.

**End**: the follow is dropped, and its item removed (`hide_rec`), when the pane works, blocks or ends, or when a new completion appears.

**Becoming the holder** (spec User Story 4, scenario 7): when this Neovim takes the project's lock, its pending follows end (the next turns are judged here), but its shown shared items stay listed: each keeps its decision as a restored item (`shared = false`, the decision unchanged, no new judge call for that turn), until the turn ends as above.

**Late placement** (spec edge case: registry not yet synced): after a registry change places agents in a newly known project, every agent of it whose current turn is finished (`idle` or `done`), not recognised by the adapter, and not yet followed or listed, gets a follow, checked right away.

**Keys on a shared item**: the same as on any waiting item.

| Key | Effect | Path |
| --- | --- | --- |
| `t`, `1`–`9` | the developer's reply | `send_reply`, `authorized_by = developer`, all 006/007 checks, an audit record first |
| `y` | sends the holder's proposal | as `t`, with `proposal` = the record's proposal |
| `m` | 018's save flow (with "Send now") | unchanged |
| `s` | skip in this tab only | view state |
| `f` | focus the pane | unchanged |

**Never**: a follower calls no judge, sends no automatic reply, and writes no `decision` record (`judge_on` stays nil for it).

**Item details**: a shared item's first line says `read by: <judge> judge (in the <tab> tab)`.

## Watches

- `judge/` folder: only while a dashboard is open, for the header.
- `audit/` folder: only while at least one follow is pending, closed when none is left. Events are debounced to 200 ms, and only the changed project's history is read again (the file name is `registry.key(project)`).

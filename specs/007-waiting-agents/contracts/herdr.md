# Herdr integration contract (slice 007)

This extends the [006](../../006-inbox/contracts/herdr.md) contract. There are **no new methods**. Replies use `pane.send_input` behind the action token, exactly like inbox answers. Verified against Herdr **0.9.5**, protocol **22** ([research](../research.md) R1, R2).

## Snapshot fields now read

| Field | Type | Use |
| --- | --- | --- |
| `agents[].completion_seq` | integer or null (optional) | The waiting episode's completion marker (R2). A wrong type makes the snapshot `incompatible`, as in 004. |
| `agents[].agent_status` values `idle`, `done` | string | Waiting items (unchanged values, newly used) |

## Who holds the connection

- **Dashboard open:** the dashboard holds it, as in 004–006.
- **Dashboard closed, Neovim running:** `watch.lua` holds it (R5).
- **Handover:** the dashboard calls `watch.stop()` before `herdr.start`, and its `BufWipeout` handler calls `watch.start()` after `herdr.stop`. There is still one connection at a time.

## Action token

- **Developer replies:** `begin_action('inbox.reply')`.
- **Automatic replies:** `begin_action('policy.reply')`.
- **Busy token:** if another action holds the token, a developer reply is refused with "another action is running", and an automatic reply becomes an `asked` decision with `action_busy`. There is never a retry.

## Errors

As in 006. In addition:

| Case | Response |
| --- | --- |
| Herdr unavailable while the watcher runs | No items and no decisions. The 004 reconnect timer keeps running. Nothing is shown until the dashboard opens. |
| `pane.read` fails for a waiting candidate | No item, because the question could not be read. It is tried once more 1 s later, and then not again for that episode. |

## Still not used

`agent.prompt` (it refuses agents that are not active named agents: `agent_not_ready`, R1), plus everything listed in 006.

## Re-verification

`tests/herdr_live.sh` adds Q-live-007 ([quickstart](../quickstart.md)).

## Amendment after dogfooding (2026-12-05)

No new method. The check before sending a waiting reply, when the snapshot gives a `completion_seq`: the same `completion_seq` as the item, then one `pane.read` (`visible`), then `inbox.on_screen(question, lines)` ([research](../research.md) R14). Without `completion_seq`: the same `state_change_seq` as when the item was listed, then the same read and `on_screen`. Q-live-007 also checks that `on_screen` finds the question in the real `pane.read` text.

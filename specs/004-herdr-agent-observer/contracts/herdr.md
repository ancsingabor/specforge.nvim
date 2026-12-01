# Herdr integration contract (slice 004)

This contract covers the Herdr capabilities SpecForge uses in this slice (FR-011). Verified against Herdr **0.9.5**, API protocol **22** ([research](../research.md) R3 to R9). Everything goes through one module, `lua/specforge/herdr.lua`. No other module opens the socket.

## Transport

- A Unix socket, found as described in R9.
- **Requests:** one JSON request per line, `{"id","method","params"}`. Replies are `{"id","result"}` or `{"id","error":{"code","message"}}`.
- **One request per connection:** the server closes the connection after replying, except for `events.subscribe`.
- **Timeouts:** 2 s to connect, 3 s for a reply. A timeout counts as "not reachable".

## Methods used (allow-list)

The module refuses every other method name with a Lua error, so a slip is caught in tests (SC-005).

| Method | Params | Result fields used | Used for |
| --- | --- | --- | --- |
| `ping` | `{}` | `type == "pong"`, `version`, `protocol` | Checking the version and the connection (FR-006). |
| `session.snapshot` | `{}` | `snapshot.{version, panes[], workspaces[], agents[]}` — fields listed in the [data model](../data-model.md#validation-of-herdr-responses) | The only source of agent state (R2). |
| `events.subscribe` | `{subscriptions:[{type}…, {type:"pane.agent_status_changed", pane_id}…]}` | First line `result.type == "subscription_started"`, then a stream of `{event,data}` or `{error}` | Triggers a delayed re-read of the snapshot (R3). |
| `pane.focus` | `{pane_id}` | `result` (any) or `error` | The focus key, the only request that changes anything in Herdr (FR-010). |

**Session-wide subscriptions:** `pane.created`, `pane.closed`, `pane.exited`, `pane.agent_detected`, `pane.moved`, `workspace.metadata_updated` and `workspace.closed`. In addition there is one `pane.agent_status_changed` subscription per known pane.

## Signals and SpecForge's response

| Signal | Response |
| --- | --- |
| Any event line | Re-read the snapshot after 100 ms. If the set of pane IDs changed, resubscribe first (new stream, then close the old one, then re-read). |
| `{"error":{"code":"events_lost"}}` | Mark agents uncertain, reconnect, resubscribe, re-read the snapshot (R4). |
| Any other `error` on the stream, EOF or a socket error | Same as `events_lost`. |
| `pane.focus` returns an error, or the pane is not in the snapshot | Message "Agent pane <id> is gone", then re-read the snapshot (FR-010). |
| Response that fails validation | `incompatible`. Show the field that failed and stop until the observer is reopened. |
| `ping.version` < 0.9.5 | `incompatible`: "Herdr <v> found; SpecForge needs 0.9.5 or later". |

## Label convention (FR-002 step 1)

- **Token key:** `specforge_feature`, on a pane or on a workspace. The pane's token wins.
- **Value:** a feature number (`004`) or a full feature folder name (`004-herdr-agent-observer`).
- **Setting it by hand** (verified with the 0.9.5 CLI; the pane ID must come first):

  ```sh
  herdr pane report-metadata <PANE_ID> --source manual --token specforge_feature=004
  herdr workspace report-metadata <WORKSPACE_ID> --source manual --token specforge_feature=004
  herdr pane report-metadata <PANE_ID> --source manual --clear-token specforge_feature
  ```

  `herdr pane current` (run inside the pane) prints the pane ID. SpecForge never writes this token in this slice.

## Not used in this slice

`agent.*`, `pane.send_*`, `pane.read`, `pane.report_*`, `workspace.*` (except reading them in the snapshot), `worktree.*`, `plugin.*`, `events.wait`. Later slices that use any of these extend this contract. Slice 005 adds `worktree.create`, `worktree.open`, `worktree.remove`, `workspace.report_metadata`, `workspace.focus`, `workspace.close`, `tab.create` and `agent.start`: see [its contract](../../005-feature-workspaces/contracts/herdr.md).

## Re-verification

`tests/herdr_live.sh` re-checks this contract against the installed Herdr ([quickstart](../quickstart.md) Q-live). Run it after every Herdr upgrade before raising the supported version.

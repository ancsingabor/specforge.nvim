# Research: SpecForge's Internal Token Counter

## R1 — Where to record

**Decision:** in `provider.run`, at its single `finish` point, inside the `vim.schedule` callback that already runs before `cb`. The record is written only when `vim.system` started the provider process (`handle.proc` is set). Outcomes:

| How the call ended | Outcome |
| --- | --- |
| Exit 0, and the result validated | `succeeded` |
| Nonzero exit, a signal, an `is_error` wrapper, invalid JSON or a failed validation | `failed` |
| `provider_timeout_ms` passed (`handle.timed_out`) | `timed out` |
| `handle:cancel('timed out')`: the judge's own timeout (`policy.run_judge`) | `timed out` |
| `handle:cancel()`: a new request replaces it, the view closes, or `kill_all` runs on `VimLeavePre` | `cancelled` |

**Rationale:** all four kinds pass through this one point (`reader.lua:497`, `reader.lua:1013`, `judges/ai.lua:13`), so FR-001 holds by construction. Some failures happen before a process starts: no provider configured, `mkdtemp` failing, or the command not found. They run no model, so they write no record (spec edge case). The judge has its own timeout, shorter than the provider's, and today it cancels the handle. Without a reason, its calls would show as `cancelled`, although the developer sees them as timeouts.

**Rejected alternatives:**
- Recording in each caller: four places to keep in step.
- A wrapper around `provider.run`: callers bypassing it would go unrecorded.

## R2 — Reading usage from provider output

**Decision:** one generic field. The output may carry a top-level `usage` object in either of two places:

- inside the claude wrapper (`{"type":"result", …, "usage": {…}}`);
- next to the result fields of a bare result object.

Four keys are read, each separately:

| Key | Count |
| --- | --- |
| `input_tokens` | input |
| `output_tokens` | output |
| `cache_read_input_tokens` | cache read |
| `cache_creation_input_tokens` | cache write |

A count is valid if it is a whole number from 0 to 2^53. Anything else, a missing key or a missing `usage` object leaves that count unknown. In a bare result, `usage` is removed before validation, because the judge rejects unexpected fields. Usage is read from stdout whatever the exit status, because Claude Code prints a wrapper with `is_error` and usage when a call fails. It is not read when the call timed out or was cancelled (there is no complete stdout).

**Rationale:** the claude preset already prints this wrapper (`--output-format json`), so it needs no special case, and FR-006's optional field is the same object for everyone. The key names follow Anthropic's usage object, which Claude Code passes through. A provider with a single cached figure puts it in `cache_read_input_tokens`. Its cache write then stays unknown, as the spec's clarification asks.

**Confirmed live (Constitution VII), 2026-12-14:** with the maintainer's consent, one minimal call through the preset's arguments on `claude` 2.1.346 exited 0 and printed a `"type":"result"` wrapper with `structured_output` and a top-level `usage` object:

```json
{"input_tokens":2,"cache_creation_input_tokens":2176,"cache_read_input_tokens":1081,"output_tokens":52,
 "output_tokens_details":{"thinking_tokens":0},"cache_creation":{"ephemeral_1h_input_tokens":2176,"ephemeral_5m_input_tokens":0},
 "iterations":[{…same four counts…}], "service_tier":"standard", …}
```

All four keys in the table are present and are whole numbers. Other findings:
- `input_tokens` excludes both cache counts. That is why it can be tiny (2) next to a large cache write (2176), and it confirms the clarification to keep cache write as its own count.
- The top-level counts are the call's totals, and `iterations` repeats them per model turn. SpecForge reads only the top level.
- The other keys (`output_tokens_details`, `cache_creation`, `iterations`, `server_tool_use` and more) are ignored, as is `modelUsage`.

**Rejected alternatives:**
- Reading `modelUsage` (per-model) or `total_cost_usd`: per-model breakdowns and prices are out of scope.
- A separate usage line on stderr: stderr is cut to 200 characters for error messages and is not structured.

## R3 — Storage and concurrency

**Decision:** a single file, `stdpath('state')/specforge/usage/v1.jsonl` (folder 0700, file 0600). Each record is one JSON line of under 200 bytes. It is written with one `uv.fs_write` on a descriptor opened with `O_WRONLY|O_APPEND|O_CREAT`, the same pattern as `audit.lua`. If the write fails, a line goes to the debug log, and the call's callback runs unchanged (FR-007).

**Rationale:**
- On a local filesystem, single `O_APPEND` writes from several processes do not interleave, which meets FR-013 without a lock.
- One file, not one per project, makes the all-time and per-project totals one read, and clearing one delete.

**Rejected alternatives:**
- One file per project, as in the audit trail: clearing and the all-time view would need a folder scan.
- SQLite: a new dependency with no current need.

## R4 — Project of a call

**Decision:** the project is the main checkout path of the registered project:

- **Reader calls:** `view.project` is the checkout path. It is mapped to its main checkout through the 010 layout cache (`layout.load()`) when that cache has an entry, and stays as it is otherwise.
- **Judge calls:** `it.main`, already resolved by the inbox. `policy.build_input` passes it, and `judges/ai.lua` forwards it in `meta`.
- **Otherwise:** `null`, shown as "no project".

The view shows the folder's name and, where two projects share a name, the full path too.

**Rationale:** FR-002 needs "which project", and 010 defines a project as its main checkout and worktrees. Only the project path is stored, never an artifact path (FR-003).

## R5 — Reading and totals

**Decision:** `usage.lua` keeps a module cache of the file offset read so far and the parsed records. Each read does the following:

1. Stat the file. If it is missing or shorter than the offset, reset the cache; the file was cleared.
2. Read from the offset to the last newline, and decode each line.
3. Count lines that fail to decode or validate as unreadable, and skip them.

Totals are computed over the cached records on demand. Day bounds use local time (FR-015):

- **Today:** `t` is at or after today's local midnight.
- **Last 7 days:** `t` is at or after the local midnight 6 days before today.

**Rationale:** the header is drawn on every dashboard refresh. An incremental read costs a stat and the new bytes. Decoding 73,000 short lines with the built-in JSON decoder takes well under a second, which meets SC-005 on first open.

## R6 — The usage view

**Decision:** a scratch buffer `specforge://usage`, read-only, like the audit view. It opens with `:SpecForgeUsage` or `U` on the dashboard. Layout and keys are in [contracts/usage-view.md](contracts/usage-view.md). Token totals are sums over the calls that reported that count. Each period and table row shows `unknown: N` when N > 0 calls had at least one unknown count, so a total is never read as complete (FR-009). The first line says the view covers only SpecForge's own model calls, not coding agents (FR-014).

## R7 — Header line

**Decision:** one line under the existing Herdr line:

- `SpecForge model calls today: N · in X · out Y`, followed by ` · M with unknown tokens` when M > 0;
- `SpecForge model calls today: none` when there were no calls.

Numbers are exact, with comma grouping, so they match the view (SC-004). The header uses the same cached totals as the view. When a record is written while the dashboard is open, the dashboard schedules a redraw.

**Rationale:** this resolves the outstanding wording question from clarification. Input and output are shown separately, because they are priced differently and the view shows them separately.

## R8 — Clearing

**Decision:** `C` in the usage view asks through the existing typed-confirmation input: `Delete all N usage records? Type clear:`. Only the exact word deletes the file and resets the cache. Anything else, or Escape, changes nothing. A call that ends during or after clearing creates a new file; that is expected.

## R9 — Tests

**Decision:**
- `fake_provider.sh` gains `SPECFORGE_FAKE_USAGE`, a JSON usage object added to the wrapper (`wrapped`, `wrapped_error`) or to the bare reply (`reply`).
- A new `tests/usage.lua` covers parsing, outcomes, the privacy probe (SC-002), totals over seeded records (SC-004), the 73,000-record timing (SC-005), concurrent appends from two headless Neovim processes (FR-013), and clearing.
- `tests/reader.lua` and `tests/waiting.lua` check that their existing calls write the expected records. Their existing expectations stay unchanged (SC-006).
- All suites run under `tests/offline.sh`, with `XDG_STATE_HOME` isolated.

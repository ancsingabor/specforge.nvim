# Provider: usage reporting and recording (Feature 013)

This extends the provider contracts of [Feature 002](../../002-semantic-spec-reader/contracts/provider.md), [003](../../003-refine-summarization/contracts/provider.md) and [009](../../009-describe-highlighted-text/contracts/provider.md). The following are unchanged: invocation, prompts, the empty temporary working folder, timeout, sanitizing, result schemas, validation and failure messages.

## Optional output field: `usage`

Every provider command may add a top-level `usage` object. None is required.

**Claude preset (and any command that prints the same wrapper):**

```json
{"type":"result","is_error":false,"structured_output":{…},
 "usage":{"input_tokens":3120,"output_tokens":412,"cache_read_input_tokens":0,"cache_creation_input_tokens":2048}}
```

**Any other command, printing the bare result object:**

```json
{"meaning":"…","equivalent":"…","undetermined":false,
 "usage":{"input_tokens":120,"output_tokens":40}}
```

| Key | Counted as |
| --- | --- |
| `input_tokens` | input |
| `output_tokens` | output |
| `cache_read_input_tokens` | cache read; a provider with a single cached figure uses this key |
| `cache_creation_input_tokens` | cache write |

**Rules:**
- Each key is optional, and other keys inside `usage` are ignored.
- A value that is not a whole number from 0 to 2^53 is unknown; a missing key is unknown too. Unknown is never zero.
- In a bare result, `usage` is removed before the result is validated, so it never makes a result invalid. A malformed `usage` never makes a call fail.
- Usage is read from stdout on any exit status, including an `is_error` wrapper or a nonzero exit. It is not read after a timeout or cancellation.

The key names were confirmed live against `claude` 2.1.346 on 2026-12-14 ([research R2](../research.md#r2--reading-usage-from-provider-output)). Only the top-level counts are read; `iterations` and other nested objects are ignored.

## `provider.run(kind, prompt, cb, meta)`

- `meta` is optional: `{ project = <main checkout path> }`. Callers that know the project pass it. A missing `meta` records `project: null`.
- `handle:cancel(reason)`: `reason == 'timed out'` records the outcome `timed out`, and any other call records `cancelled`. What the callback receives is unchanged.
- **The record:** after a provider process has started, exactly one usage record is appended when the call ends ([data model](../data-model.md#usage-record)). It is written in the scheduled callback, before `cb`. No record is written when the call fails before a process starts (no provider, no temporary folder, command not found).
- **Isolation (FR-007):** if writing the record raises or fails, a line goes to `debug.log`, and `cb` runs with the same result and error as without the counter.

| Caller | `kind` → record kind | `meta.project` |
| --- | --- | --- |
| `reader.lua`, file brief | `brief` → `brief` | Main checkout of `view.project` (010 layout cache), or `view.project` |
| `reader.lua`, word explanation | `explanation` → `word` | as above |
| `reader.lua`, passage explanation | `passage` → `passage` | as above |
| `judges/ai.lua` | `judge` → `judge` | `input.project`, set by `policy.build_input` from `it.main` |

`policy.run_judge` cancels the provider handle with `'timed out'` when its own timeout passes.

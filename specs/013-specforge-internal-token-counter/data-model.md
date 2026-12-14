# Data Model: SpecForge's Internal Token Counter

## Usage record

One JSON line in `stdpath('state')/specforge/usage/v1.jsonl`, appended once per provider call that started a process ([research R1](research.md#r1--where-to-record), [R3](research.md#r3--storage-and-concurrency)).

| Field | Type | Meaning |
| --- | --- | --- |
| `v` | `1` | Record format version. It is file-format metadata, not data about the call, so FR-002's list is unaffected. |
| `t` | integer | Start time of the call, in Unix seconds. Days are derived in local time when read (FR-015). |
| `project` | string or `null` | Main checkout path of the registered project; `null` means "no project" ([R4](research.md#r4--project-of-a-call)) |
| `kind` | `"brief"`, `"word"`, `"passage"` or `"judge"` | Mapped from the provider request kind: `brief`, `explanation`, `passage`, `judge` |
| `outcome` | `"succeeded"`, `"timed out"`, `"failed"` or `"cancelled"` | How the call ended |
| `in`, `out`, `cr`, `cw` | integer or absent | Input, output, cache-read and cache-write tokens. Absent means unknown, never zero (FR-004). |

Example:

```json
{"v":1,"t":1797220800,"project":"/Users/dev/specforge","kind":"brief","outcome":"succeeded","in":3120,"out":412,"cr":0,"cw":2048}
```

**Validation on read.** A line is skipped and counted as unreadable when it:
- is not a JSON object;
- has `v` other than 1;
- has `t` that is not an integer;
- has `kind` or `outcome` outside the lists above;
- has `project` that is neither a string nor null.

A token field that is present but not a whole number from 0 to 2^53 is read as unknown.

**Never stored (FR-003):**
- prompt text, artifact text, artifact paths;
- model output, provider error text;
- the provider command and its arguments.

**Lifecycle:** records are only ever appended. They are deleted only all at once, by clearing (FR-012), which removes the file.

## Usage totals (computed, not stored)

Usage totals are computed for each **period** (`today`, `last 7 days`, `all time`) and, within a period, for each **group**:
- the whole period;
- each kind;
- each project, with `null` shown as "no project".

| Value | Definition |
| --- | --- |
| `calls` | Number of records |
| `by_outcome` | Calls per outcome: `succeeded`, `timed out`, `failed`, `cancelled` |
| `in`, `out`, `cr`, `cw` | Sum of that count over the records where it is known |
| `n_in`, `n_out`, `n_cr`, `n_cw` | Number of records where that count is known |
| `unknown` | Number of records with at least one count unknown |

A period with `unknown > 0` always shows `unknown` next to its token sums (FR-009).

**Display rule (SC-003):** when `n_x == 0`, no call in the group reported that count. It is then shown as `—`, never as `0`. A `0` appears only when at least one call reported it, and the reported values add up to 0.

## Reader cache (in memory)

| Field | Meaning |
| --- | --- |
| `offset` | Bytes of the file already read, up to the last complete line |
| `records` | Records parsed so far |
| `unreadable` | Number of lines skipped |
| `error` | Set when the file exists but cannot be opened or read (permissions, I/O); `nil` otherwise. The cache keeps its last good records. |

The cache resets when the file is missing or shorter than `offset` ([R5](research.md#r5--reading-and-totals)).

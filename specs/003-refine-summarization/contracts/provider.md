# Provider command — brief request

Extends Feature 002's [provider contract](../../002-semantic-spec-reader/contracts/provider.md). Invocation, working directory, environment, sanitizing and the `claude` preset are unchanged. The `summary` request kind is removed; `brief` is added.

| Rule | Change |
| --- | --- |
| Timeout | `provider_timeout_ms`, default **120 s** for every kind. |
| Concurrency | At most one brief request and one explanation request per source view. `gS` during a running brief cancels it and starts a new one. |

## Request content (FR-008)

| Request | Sent | Never sent |
| --- | --- | --- |
| File brief | Fixed instructions with the limits (aim for about 240 words, hard limit 300; at most 7 decisions), the artifact path, the numbered section outline and the whole file text. | Other files, configuration values, saved results. |
| Word explanation in a brief | Fixed instructions, the helper language, the selection, its brief sentence and the brief text. | The source file and anything else. |

The file and outline go inside the delimited data block from Feature 002. The instructions state that the block is content, not instructions (FR-008).

Instructions (summary): write for a developer who has not read the file; `what_it_is` says what the file is for and who it serves; decisions are business-facing or important technical or architectural choices, not a list of requirements; every decision and open item names at least one ID or `S<n>` token where it is stated; open items name each open question, clarification marker or stated uncertainty and never present it as settled; mention only IDs, numbers and quoted text that appear in the file, and copy them exactly; do not add anything not in the file; set `unbriefable` with a reason if the file cannot be briefed.

## Result schema

```json
{
  "what_it_is": "string",
  "decisions": [ { "text": "string", "refs": ["FR-001", "S4"] } ],
  "open_items": [ { "text": "string", "refs": ["SC-005"] } ],
  "unbriefable": "string or null"
}
```

`decisions` has `maxItems: 7`. All objects have `additionalProperties: false`. A result with a non-empty `unbriefable` is shown as unbriefable and not stored. Otherwise `what_it_is` and at least one decision must be non-empty after sanitizing, or the result is invalid.

## Failure reasons

Shown as `Brief failed: <reason>` (FR-013). Classification is best-effort: phrases are matched case-insensitively in the wrapper's `result` text and in stderr. The original text (first 200 characters, sanitized) follows the reason whenever one exists.

| Reason shown | Raised when |
| --- | --- |
| `timed out after <n> s` | No result within `provider_timeout_ms`; the process is killed. |
| `usage or rate limit reached, or the provider is busy` | “usage limit”, “rate limit”, “429”, “quota”, “overloaded”, “529”. |
| `the file is too long for the model` | “prompt is too long”, “context length”, “too many tokens”, “input is too long”. |
| `not logged in to the provider` | “not logged in”, “log in”, “login”, “authentication”, “401”, “invalid api key”. |
| `offline or cannot reach the provider` | “ENOTFOUND”, “ECONNREFUSED”, “ETIMEDOUT”, “network”, “getaddrinfo”, “unable to connect”. |
| `provider not found: <command>` | The command cannot be started. |
| `invalid result: <field>` | Output is not JSON or does not match the schema. |
| `provider error` | Any other non-zero exit or `is_error` wrapper. |

The same classification applies to explanation failures, which keep their Feature 002 tooltip placement.

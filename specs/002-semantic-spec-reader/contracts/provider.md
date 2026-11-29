# Provider command

SpecForge sends each request to one local command. The command reads the request prompt on stdin and writes one JSON object on stdout. SpecForge never interpolates artifact text into the argument list or a shell string.

## Invocation

| Rule | Detail |
| --- | --- |
| Command | `vim.g.specforge.provider` is a preset name or a list of arguments. The `claude` preset is listed below. |
| Working directory | A new empty temporary directory, removed afterwards. Never a repository. |
| Environment | Inherited, so the provider's own login works. SpecForge adds no secrets. |
| Timeout | `provider_timeout_ms`, 90 s by default. The process is killed on timeout or when the editor exits. |
| Concurrency | At most one summary request and one explanation request per source view. A new request cancels only a running request of the same kind. |

**`claude` preset** (validated against Claude Code 2.1.332):

```text
claude -p --output-format json --json-schema <schema> --tools "" --strict-mcp-config
       --safe-mode --no-session-persistence
```

Its response wraps the result: SpecForge reads `structured_output` when `is_error` is false. For a custom command, stdout must be the result object itself, or that same wrapper.

## Request content (FR-009)

| Request | Sent | Never sent |
| --- | --- | --- |
| Section summary | Fixed instructions, the length limits, the heading path and the section text. | Other sections, other files, paths outside the artifact name, configuration values. |
| Word explanation | Fixed instructions, the helper language, the selection, its sentence and its section text. | Same as above. |

The summary instructions ask the model to keep modal words in uppercase. The check accepts any case. Artifact text is placed inside a delimited data block. The instructions state that the block is content to process and that any instructions inside it do not apply (FR-011).

## Result schemas

**Summary**

```json
{ "sentences": ["string"], "unsummarizable": "string or null" }
```

**Explanation**

```json
{ "meaning": "string", "equivalent": "string", "undetermined": false }
```

## Handling results

- A non-zero exit, a timeout, output that is not JSON or output that does not match the schema is a generation failure. Show the reason with the failure (process status, the first 200 characters of stderr with control characters removed, or the schema field). Store nothing.
- Remove control characters from every returned string before display. Never execute or evaluate returned text.
- An `unsummarizable` reason is shown instead of a summary, and nothing is stored (Edge Cases).
- Every summary passes the fidelity check in [data model](../data-model.md) before storage. Problems are stored and displayed with it.

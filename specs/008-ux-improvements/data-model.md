# Data Model: UX Improvements (008)

Nothing new is stored. All of the state below lives in memory or in the developer's configuration.

## Named style

| Field | Rule |
| --- | --- |
| `name` | `SpecForge…`, one of the names in [styles](contracts/styles.md) |
| `default` | a link to a standard group, or for `SpecForgeQuestion` the attributes built from `Visual` (research R2) |
| `defined_by` | the developer or the colourscheme first, SpecForge's default otherwise (`default = true`) |

Lifecycle: styles are defined when the plugin loads and again on every `ColorScheme`.

## Style mark (per render)

`{ line, col_start, col_end | whole_line, group }`. The dashboard's `build()` and the inbox's `_render_view()` collect them next to their lines. `ui.apply` sets them in the namespace `specforge_ui` after each render and clears the previous ones. A mark's position comes only from where SpecForge placed the text (FR-010).

## Agent configuration (extended)

`vim.g.specforge.agent` and `vim.g.specforge.project_agents[<checkout>]`:

| Field | Rule |
| --- | --- |
| `kind`, `args` | unchanged (005) |
| `start_line` | *new, optional.* A string of at most 256 characters with no control characters. `''` turns typing off. `{name}` is replaced by the feature name. When absent, the preset's `M.start_line` is used, if the preset has one. |

## Preset (adapter module) — extended

| Field | Rule |
| --- | --- |
| `start_line` | *optional* default template. `claude`: `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/{name} ` |
| `start_ready(screen)` | *optional, pure.* Returns true when the screen shows an empty input box ready for text. `claude`: the input box is at the bottom and no numbered menu is shown. |

## Start-line outcome (on the start's result)

`out.start_line = { state = 'typed' | 'copied', line, pane_id?, reason? }`

| state | When | Dashboard |
| --- | --- | --- |
| `typed` | one `pane.send_input` without keys succeeded | cursor on `g:<pane_id>`; "Started N. The next step is waiting in the agent's input; press f on the agent to open it." |
| `copied` | no template, agent not ready or not idle within 30 s, `start_ready` said no, the send failed, or an earlier step failed with the workspace usable | `setreg('"', line)`; "… Next step copied (<reason>): <line><describe the feature>" |

The workspace action log records the `start_line` step as `ok`, or as `skipped` with the reason (FR-015). The log never contains the line's text beyond the template and the feature name, which are both the developer's own.

## Agent view (extended)

`v.workspace_label`: the sanitized `label` of the agent's Herdr workspace from the snapshot, cut to 40 characters, or nil.

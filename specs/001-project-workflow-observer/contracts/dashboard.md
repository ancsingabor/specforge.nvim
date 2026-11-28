# Neovim dashboard

Run `:SpecForge` to open the dashboard. A newly opened dashboard refreshes every registered project once. Focusing an already open dashboard preserves its observation times. The dashboard exposes these buffer-local actions with visible key hints.

| Key | Action and observable result |
| --- | --- |
| j / k | Move between rows. Each project shows its name and canonical path. |
| Enter | Expand a project or feature, or open the selected original artifact. |
| a | Prompt for a checkout. Validate and register that checkout only. |
| d | Prompt for an approved root, show the resolved target and discover supported projects under it. Register discoveries once and show traversal errors with their paths. |
| r | Refresh all registered projects and features. Keep discovery separate. |
| x | Remove the selected project's registry entry; retain repository files. |
| q | Close the dashboard. |

Distinguish the project constitution from feature artifacts. Show feature identity, phase and reason, last observation time, missing artifacts and separate execution status. Empty lists and failures have visible explanations. File edits made elsewhere appear on the next refresh or reopening. A new registration can populate its own row immediately.

Open the validated literal path in a separate Neovim window. Use a read-only view without repository autocommands, modelines or swap creation during the load. Preserve existing modified buffers. A missing, unsafe or replaced target produces an item-level error and leaves navigation usable. Never interpolate a path into an Ex or shell command.

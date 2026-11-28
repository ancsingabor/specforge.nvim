# Design decisions

| Decision | Evidence and rationale | Alternative considered |
| --- | --- | --- |
| Build a native Lua plugin using Neovim's bundled APIs. | Neovim 0.12.2 exposes scratch buffers, buffer-local keymaps, JSON and libuv. A single process can render the dashboard and open files offline. | A separate TypeScript service adds a runtime and a message protocol. |
| Read the installed Spec Kit layout directly. | The local root resolver checks for a directory named `.specify`. The specify workflow creates numbered feature directories. The active feature pointer selects only one, so enumerate siblings under `specs/`. | Invoking project scripts would run untrusted code and return only the active feature. |
| Store membership per checkout in Neovim's state directory. | Canonical checkout paths distinguish worktrees and collapse aliases. Atomic changes to separate entries avoid losing another session's unrelated registration. Observations can be rebuilt on open. | A shared JSON list needs coordinated updates. SQLite adds a dependency for simple membership. |
| Discover with an iterative directory queue. | Bounded asynchronous reads keep Neovim responsive at arbitrary depth. Check resolved containment before descent, track visited directories and stop below recognized projects. | A shell glob gives less control over boundaries, errors and pruning. |
| Use the current Neovim instance to open source. | Herdr's mod already provides a persistent Neovim editor per tab and a file-opening command. The observer can use native editor operations inside an existing editor. Cross-tab routing has no acceptance requirement in this slice. | Rebuilding Herdr's picker or requiring its app would add a second navigation path. Herdr compatibility has not been exercised. |

Local references (repository root): `.specify/scripts/bash/common.sh`, `.specify/init-options.json`, `.agents/skills/speckit-specify/SKILL.md`. The checked-in feature directory is a sequential-layout example. The compatibility baseline for tests is Neovim 0.12.2.

API references: [Neovim standard paths](https://neovim.io/doc/user/starting/#standard-path), [Neovim libuv](https://neovim.io/doc/user/luvref/), [Herdr mod README](https://github.com/ChmaraX/herdr-nvim/blob/main/README.md).

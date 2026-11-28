# Validate Feature 001

Use this guide after implementation. Run from the SpecForge repository root on macOS with Neovim 0.12.2. The headless runner below is a planned implementation deliverable. It must isolate its state and fixtures and exit nonzero on any failed assertion.

~~~sh
nvim --version
git rev-parse HEAD
nvim --headless --clean -l tests/observer.lua
~~~

For offline evidence (FR-008, SC-004), run the same suite with all network access denied. The script first checks that a probe connection fails under the macOS `sandbox-exec` deny profile, then runs the runner inside it; child editor sessions and Git inherit the denial. Run it from a normal terminal, because `sandbox-exec` cannot start inside another sandbox.

~~~sh
tests/offline.sh
~~~

The independent reviewer records the tested commit, working tree state, results and failures. Use a clean checkout for evidence tied to a commit.

| Requirement | Headless fixture and expected result |
| --- | --- |
| FR-001, FR-002 | Scan a nested approved tree containing a cycle, alias, escaping link and a project inside another project. Expect one entry per canonical checkout, no outside reads, no nested-project traversal. Include two Git worktrees of the same repository. |
| FR-003–005 | Include an empty project, sequential and timestamp feature folders, inactive features and a separate constitution. Exercise every FR-004 table row, whitespace-only text and the SC-003 conflicting fixture (spec and task list present, plan missing). Check labels, reasons, original paths and unavailable execution status. |
| FR-006, FR-007 | Add, change and remove files externally. Check one refresh per opening and manual-only updates while open. Simulate unreadable paths and disappearance before opening. Also redirect a registered checkout path outside the approved root between observations. Manual refresh and reopening must report it unavailable without reading the new target. A healthy project stays usable. Confirm failed refresh preserves prior time. |
| FR-008 | Restart with the same isolated state, remove a project, restart again. Across all four stories, snapshot each checkout after deliberate fixture edits and immediately before each observer action. Compare inventory and bytes after the action finishes; run offline. Exercise duplicate registrations, interrupted writes and overlapping refresh/removal. |

For a manual smoke test, start an isolated session. The runtime path must include this checkout at startup so Neovim loads the planned plugin entry point.

~~~sh
sf_state=$(mktemp -d)
XDG_STATE_HOME="$sf_state" nvim -u NORC -i NONE --cmd 'set runtimepath^=.' +'SpecForge'
~~~

`-u NORC` skips the user configuration, so the runtime path set by `--cmd` survives startup. Without it, a plugin manager that resets the runtime path (for example lazy.nvim, used by LazyVim) removes the checkout and `:SpecForge` is undefined (E492). To try the plugin inside your own configuration instead, add the path after startup and load the entry point explicitly:

~~~sh
nvim -c 'set runtimepath^=.' -c 'runtime plugin/specforge.lua' -c 'SpecForge'
~~~

For everyday use with lazy.nvim, register the working copy as a local plugin spec: `{ dir = "~/path/to/specforge", cmd = "SpecForge" }`.

Use the [dashboard controls](contracts/dashboard.md) to register SpecForge and discover a second project in a disposable approved folder. Expand both, open a spec and check its full source path. Create a plan in the disposable feature using a second editor. Confirm the dashboard shows the previous observation until manual refresh. Close the dashboard, change the fixture again and reopen it to see the new state. Restart using the same state directory and verify removal persists. Record these outcomes for SC-001 through SC-004.

For SC-005, time discovery from root approval to the final result and refresh from the keypress to the last updated project. Record Mac and editor version, approved folder count, directories traversed, project and feature counts, elapsed times and errors. Agree on separate limits and repeat against the same workspace before acceptance. Record missing evidence as outstanding.

# Feature 001 verification

Independent review of T019 on 2026-11-28. The acceptance runner passed all 26 cases. Separate checks confirmed all four requested file-opening behaviors and found one editor-wide side effect. Opening an artifact with modelines suppressed also disabled the global `modeline` option for subsequent buffers.

## Tested revision and runner

I used a separate, detached checkout on macOS arm64. `git status --porcelain=v1 --ignored` was empty immediately before the recorded run. After the run, no tracked or unignored files had changed. Neovim had generated an ignored `nvim.log` in the test checkout.

```text
$ git rev-parse HEAD
f265cf6d97eda132aaa6c834cb058e4c9ab44f0c
$ nvim --version
NVIM v0.12.2
Build type: Release
LuaJIT 2.1.1780076327
Run "nvim -V1 -v" for more info
$ nvim --headless --clean -l tests/observer.lua
26 passed, 0 failed
```

The runner exited with status 0. The paths and assertions below refer to this commit. Coverage ratings describe what `tests/observer.lua` verifies against the [quickstart](quickstart.md) and [requirements](spec.md).

## Requirement coverage

- **FR-001 — Covered.** The discovery fixtures assert deep descent, cycle termination, stopping at a project while continuing with siblings, root-as-project handling, and refusal to inspect an escaping link. The outside-target case instruments filesystem calls and sees none targeting the external directory. The keyboard case verifies direct registration with `a`, cancellation without registering anything, and discovery with `d` after explicit approval. The refresh case checks that a new unregistered checkout is not discovered implicitly. [Discovery and approval cases](../../tests/observer.lua#L369) · [No implicit discovery](../../tests/observer.lua#L717)

- **FR-002 — Partial.** The discovery result includes fixtures reporting versions `1.4.0` and `9.9.9`, and collapses aliases and overlapping roots to canonical paths. Two real Git worktrees are separate entries. Both worktree copies of the same feature open at the exact selected path with different content. The tests do not assert the rendered path for both worktrees or verify that a feature present in only one worktree is absent from the other. [Version and canonical identity](../../tests/observer.lua#L369) · [Alias and overlapping roots](../../tests/observer.lua#L423) · [Git worktree discovery](../../tests/observer.lua#L503) · [Worktree source opening](../../tests/observer.lua#L672)

- **FR-003 — Partial.** The naming and inventory cases assert the exact list of sequential, timestamp and inactive features, exclude a notes folder, and check supporting artifacts. Dashboard cases assert the rendered project-level constitution, the conflicting feature row and both explained empty states. The suite does not directly assert the displayed project names or the complete rendered list of feature identities. [Folder naming](../../tests/observer.lua#L290) · [Feature inventory, dashboard expansion and empty projects](../../tests/observer.lua#L573)

- **FR-004 — Partial.** The phase-table unit case and filesystem fixtures exercise all eight spec rows, whitespace-only files, and unreadable or unsafe artifacts. The inventory case checks phase reasons, feature observation timestamps and the missing plan. The conflict case checks the rendered missing-plan reason and opens both available original files. Failed refresh tests check retained time, the outdated marker, first-read unavailability and sibling recovery. The suite does not assert the exact rendered feature timestamp, the retained timestamp for a single failed feature inside a healthy checkout, or that elapsed time alone never adds an outdated marker. [Phase table](../../tests/observer.lua#L299) · [Filesystem and conflict checks](../../tests/observer.lua#L573) · [Refresh failure checks](../../tests/observer.lua#L749)

- **FR-005 — Covered.** The dashboard expansion case checks the separate `execution: unavailable` text and rejects running, blocked and finished claims in the rendered fixture, which includes complete, incomplete and conflicting evidence. [Execution status assertions](../../tests/observer.lua#L618)

- **FR-006 — Partial.** The command case checks dashboard focus, close and buffer-local controls. The expansion and worktree cases check keyboard expansion and opening exact original files through the activation handler. The refresh case counts one initial refresh per registered project, confirms focus and idle events are passive, and checks that `r` picks up file additions, a deletion and a new feature without adding a new project. Reopen tests confirm updated observations and a healthy sibling, but do not count exactly one refresh per project on reopening. The guide's in-place content edit and the full keyboard path to source opening lack direct assertions in this suite. The separate safety check below exercises source opening with Enter. [Command and controls](../../tests/observer.lua#L324) · [Exact original files](../../tests/observer.lua#L618) · [Refresh lifecycle](../../tests/observer.lua#L717)

- **FR-007 — Covered.** Registration tests reject unsupported, missing, non-directory and unreadable paths, show an explanation for each attempted registration, then register a healthy project. Refresh tests show unavailable or outdated data and keep healthy projects or features usable. The redirected-checkout case exercises manual refresh, reopening and source activation, checks the redirect error and prior time, and records zero monitored filesystem calls on the new target. The boundary case checks item errors for unsafe and vanished sources and verifies navigation continues. [Registration errors](../../tests/observer.lua#L470) · [Failed and partial refresh](../../tests/observer.lua#L749) · [Redirected checkout](../../tests/observer.lua#L815) · [Source errors](../../tests/observer.lua#L1026)

- **FR-008 — Partial.** Separate editor sessions sharing isolated registry state prove registration and removal survive restarts. Registry cases cover duplicate adds, a simulated leftover partial write, corrupt records, concurrent unrelated updates and removal during refresh. Inventory and byte snapshots bracket selected discovery, registration, observation, refresh and source-open actions. The restart case compares one aggregate snapshot across several operations. The suite does not bracket every observer operation individually as SC-004 requires. It also does not assert network isolation or absence of LLM calls. The exact runner passed in the available network-restricted environment, but an additional run with an explicit macOS network-deny profile could not start because `sandbox-exec` returned `Operation not permitted`. Strict offline evidence remains outstanding. [Snapshot helper](../../tests/observer.lua#L154) · [Duplicate and partial registry records](../../tests/observer.lua#L519) · [Restart, removal and concurrency](../../tests/observer.lua#L882)

## Independent file-opening checks

I used a separate headless session with disposable fixtures and registry state. I opened the dashboard with `:SpecForge`, expanded the rows and activated each artifact using its mapped Enter key.

- **Ex metacharacters — Pass.** The checkout path contained spaces and the literal characters in `%#|$HOME [x] 'q"`. The selected spec opened under its exact absolute name in a separate window with the expected content. The fresh buffer was read-only and nonmodifiable, had no swap file with session swap enabled, and did not fire the monitored buffer autocommands.
- **Escaping link — Pass.** After the dashboard showed a regular task list as present, I replaced it with a symlink to a file outside the checkout and pressed Enter without refreshing. The task row showed an error identifying the escape, the dashboard remained active, no buffer was created for either name, and the monitored buffer autocommands did not fire. The next source could still be opened.
- **Untrusted modeline — Pass for suppression.** A normal-load control with `vim: set ts=3 :` set its buffer's `tabstop` to 3. The same modeline in the artifact left its buffer at 8 with modelines enabled globally before activation.
- **Already modified buffer — Pass.** Opening a loaded plan reused the same buffer, preserved its unsaved text and modified flag, and left it writable and modifiable. The file on disk retained its original content.

**Failure found outside the runner.** The independent modeline check also asserted that opening the artifact preserved the global option. Immediately before Enter, the dashboard buffer had local `modeline=false` while `nvim_get_option_value('modeline', { scope = 'global' })` returned `true`. Immediately after opening the artifact, the global value was `false`. `modelines` stayed at 5. The opener saves `vim.o.modeline` while the dashboard is current and assigns that value back after switching buffers. The existing boundary test checks that the artifact modeline is ignored and does not assert preservation of the global setting. [Source opener](../../lua/specforge/dashboard.lua#L381) · [Runner boundary case](../../tests/observer.lua#L974)

The quickstart's interactive dogfooding and SC-005 timing measurements remain outstanding under T020. This review changed only this report.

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

## T019 re-verification — 2026-11-28

The modeline defect is fixed. All 28 acceptance cases passed. FR-001 through FR-007 are Covered. FR-008 remains Partial because the runtime guards cover selected interfaces in one editor process and the explicit offline run is still outstanding.

### Revision and runner

I ran the suite on macOS arm64 in a separate, detached checkout. Before the run, `git status --porcelain=v1 --ignored` had no output. After the checks, the only entry was the ignored `nvim.log`. The runner exited with status 0.

```text
$ git rev-parse HEAD
5626c2e93ab9c44819ae0b35e2929e2eb06b046e
$ nvim --version
NVIM v0.12.2
Build type: Release
LuaJIT 2.1.1780076327
Run "nvim -V1 -v" for more info
$ nvim --headless --clean -l tests/observer.lua
28 passed, 0 failed
```

### Independent source-opening check

I ran the same standalone headless probe at both revisions with disposable fixtures and isolated registry state. I opened `:SpecForge` and used its Enter mapping to expand the project and feature and open the original spec. Immediately before Enter, the dashboard buffer had local `modeline=false` and `nvim_get_option_value('modeline', { scope = 'global' })` returned `true`.

- At `f265cf6`, the global value changed to `false`. Normal loads before and after the artifact gave `tabstop=3` and `tabstop=8`, respectively, for identical `vim: set ts=3 :` modelines.
- At `5626c2e`, the global value stayed `true`. Both normal loads gave `tabstop=3`. The artifact kept `tabstop=8` at both revisions. Global `modelines=5` and `eventignore=CursorHold` were preserved.
- At `5626c2e`, the probe also verified the exact Ex-metacharacter path and expected contents in a separate, read-only, nonmodifiable window buffer with swap and the monitored autocommands suppressed. A task file replaced by an escaping symlink after observation produced a row error without loading either path. Enter on the next artifact reused a modified plan buffer and preserved its unsaved text, writable state and original disk contents. [Source opener](../../lua/specforge/dashboard.lua#L381) · [Runner regression](../../tests/observer.lua#L1137)

### Updated requirement coverage

- **FR-001 — Covered.** Direct registration and explicit discovery approval are exercised through the mappings. The fixtures check deep traversal, cycles, pruning and sibling discovery, the approved root itself, and zero monitored reads on the target of an escaping link. Refresh leaves a new unregistered checkout undiscovered. [Discovery and approval](../../tests/observer.lua#L369) · [Refresh](../../tests/observer.lua#L749)
- **FR-002 — Covered.** The suite recognizes fixtures reporting versions `1.4.0` and `9.9.9`, deduplicates canonical paths across aliases and overlapping roots, and opens the distinct original from each real Git worktree. The new assertions check both displayed folder paths and the worktree-only feature's presence and absence in the respective observations. A separate probe expanded each of two real worktrees and checked the exact visible feature list, with a different exclusive feature in each. [Discovery and identity](../../tests/observer.lua#L369) · [Worktree rendering and source opening](../../tests/observer.lua#L696)
- **FR-003 — Covered.** The inventory includes sequential, timestamp and inactive features and excludes the notes folder. The new runner assertion checks the rendered project name and all feature row IDs in order. One feature ID is also checked directly in the buffer text. The separate worktree probe checked both project names, the literal feature labels, and the project-level constitution. The suite checks artifact inventory and both explained empty states. [Inventory](../../tests/observer.lua#L573) · [Dashboard and empty states](../../tests/observer.lua#L618)
- **FR-004 — Covered.** The phase-table and inventory cases check all eight combinations, expected artifact states and uncertainty reasons. The new assertions check the exact rendered feature timestamp and the original time and outdated reason retained after one feature fails inside a healthy checkout. A healthy sibling gets a newer time. The runner checks that elapsed time alone does not produce an outdated marker. The separate probe also left an expanded feature list visible, re-rendered after 1.2 seconds and verified identical lines. [Phase table](../../tests/observer.lua#L299) · [Rendered evidence](../../tests/observer.lua#L618) · [Refresh and retained timestamps](../../tests/observer.lua#L749)
- **FR-005 — Covered.** The rendered fixture shows execution status separately as unavailable and rejects running, blocked or finished claims across complete, incomplete and conflicting artifact evidence. [Execution status assertions](../../tests/observer.lua#L643)
- **FR-006 — Covered.** The runner now follows Enter from project and feature rows to the exact original spec in a separate window. Manual refresh observes an addition, a deletion, a new feature and an in-place edit that makes a plan empty. Initial opening and reopening each produce two refresh completions for two projects. The separate probe counted one read per checkout on each opening. Focus and idle stay passive and new checkout discovery remains explicit. [Keyboard source opening](../../tests/observer.lua#L618) · [Refresh lifecycle](../../tests/observer.lua#L749)
- **FR-007 — Covered.** Unsupported, missing, non-directory and unreadable paths get local explanations. Refresh failures leave healthy projects and features usable. The redirected-checkout test records zero monitored filesystem calls against the new target across refresh, reopen and activation. Unsafe and vanished artifacts get item errors, and the independent late-link check verified that the next source still opens. [Registration errors](../../tests/observer.lua#L470) · [Redirected checkout](../../tests/observer.lua#L865) · [Source errors](../../tests/observer.lua#L1203)
- **FR-008 — Partial.** The separate editor sessions prove registration and removal persist across restarts. The new SC-004 case closes the previous per-operation snapshot gap for the tested workflow. It compares inventory and bytes after each of 11 dashboard actions and separately around a fresh editor launch and dashboard opening. The full persistence scenario also compares the repository snapshots across both restarts. Duplicate registration, interrupted writes and overlapping updates retain their coverage. [Persistence](../../tests/observer.lua#L932) · [Per-operation snapshots](../../tests/observer.lua#L1038)

For FR-008, the source scan checks all four plugin files for known network and process entry points. I also reviewed their imports and I/O call sites and found local filesystem, editor and registry operations and no LLM integration. The runtime wrappers record calls to selected network, process and shell APIs and forward any calls they receive. They recorded zero calls during the 11 dashboard actions. The wrappers are restored before the child editor is launched, and the child runs without them. This supports offline operation for the exercised paths. For SC-004's offline-session requirement, I looked for a run that enforced network denial across the parent and the restart sessions. The macOS `sandbox-exec` network-deny preflight failed with `sandbox_apply: Operation not permitted`, so that run remains outstanding. [Source scan and runtime guards](../../tests/observer.lua#L1027) · [Child editor setup](../../tests/observer.lua#L914)

T020 interactive dogfooding and SC-005 timing measurements remain outstanding. This re-verification changed only this report.

## FR-008 re-verification — 2026-11-28

**FR-008 — Partial.** The observer suite passed at `8f3dd3551ff8c6b6a684b55b693912dda7fa2b65`. Persistence, repository preservation and child-session guard coverage are verified. The maintainer's offline transcript is pending, so this review has no confirmed run under explicit network denial.

```text
$ nvim --headless --clean -l tests/observer.lua
29 passed, 0 failed
```

The runner exited with status 0 on Neovim 0.12.2. The persistence case verifies that registration survives one restart and removal survives a second, with matching repository inventory and bytes. SC-004 checks inventory and bytes around 11 dashboard actions and a fresh editor launch that opens the dashboard. The source scan also passed across all four plugin files. [Persistence](../../tests/observer.lua#L958) · [Source scan and SC-004](../../tests/observer.lua#L1053)

The child helper installs the same 11 network, process and shell API wrappers used by the parent SC-004 case before loading observer code. The wrappers record and forward calls, and a recorded call makes the child exit with status 3. The regression test invokes `vim.fn.system` and checks both the exit status and the diagnostic. The guarded restart and concurrency cases passed. [Child helper and regression](../../tests/observer.lua#L920) · [Parent guards](../../tests/observer.lua#L1064)

`sh -n tests/offline.sh` passed. The script probes HTTPS with `curl` under the macOS `(deny network*)` profile, then runs the entire suite under the same profile. The editor children and Git inherit the denial. Any probe failure produces the same message, including a failed sandbox launch, DNS error or timeout. The message alone is therefore insufficient evidence. A completed suite run is also needed to show the runner launched under the profile. [Offline runner](../../tests/offline.sh#L7)

## FR-008 maintainer offline run — 2026-11-28

**FR-008 — Covered.** The maintainer, who is independent of the implementer, executed both runs below on the same Mac from a normal terminal at `8f3dd3551ff8c6b6a684b55b693912dda7fa2b65`. The only uncommitted change was this report, which the runner does not read. The implementer only recorded the transcripts in this section.

The completed suite run shows that the runner launched under the `(deny network*)` profile and passed with network access denied to the parent editor, the child editor sessions and Git.

```text
$ tests/offline.sh
offline: network-deny profile active (probe connection failed as expected)
PASS  FR-008: child-session guard fails a session that starts a process
PASS  US4: registration survives restart, removal survives a second restart, repos untouched
PASS  SC-004: each observer operation preserves inventory and bytes; no network or process use
… (all 29 cases PASS)
29 passed, 0 failed
```

The unsandboxed control run uses the same probe. It shows that the network was reachable, so the probe failed inside the profile because of the denial rather than DNS, a timeout or a missing connection.

```text
$ /usr/bin/curl -sS -m 5 -o /dev/null https://example.com && echo "control: network reachable"
control: network reachable
```

Together with the persistence, per-operation snapshot, child-session guard and source-scan evidence recorded above, this resolves the outstanding offline-session evidence. FR-001 through FR-008 are Covered at `8f3dd35`, so T019 passes. T020 interactive dogfooding and the SC-005 timing limits remain outstanding.

## T020 dogfooding and SC-005 — 2026-11-28

The maintainer dogfooded SpecForge interactively in their own LazyVim configuration (Neovim 0.12.2, macOS 27.2.1, Apple M2, arm64), loaded through a local lazy.nvim spec. The implementer recorded the outcomes and took the precise refresh timing below.

| Criterion | Outcome |
| --- | --- |
| SC-001 | Discovery of `~/Munka` listed each of the 8 Spec Kit projects once. SpecForge's feature showed the expected inventory, with spec, plan, task list, 3 supporting documents, 2 contracts, 1 checklist and the project constitution. **Pass.** |
| SC-002 | Using only the keyboard, the maintainer expanded projects and features, opened sources read-only in a split and saw an external edit appear only after `r`. The observation time stayed unchanged until refresh. **Pass.** |
| SC-003 | Covered by the headless fixtures (see T019). No dogfooding case showed an execution claim. All rows show `execution: unavailable`. **Pass.** |
| SC-004 | The maintainer removed `specguard` with `x` and restarted Neovim. The reopening refresh did not include it, and the next discovery counted it as new. Its folder, `.specify/` and Git working tree were unchanged. Byte preservation is covered offline by T019. **Pass.** |
| SC-005 | See below. **Pass.** |

**SC-005 workspace and timings.** The approved folder is `~/Munka`, with 65,569 directories traversed, 8 projects, 13 features, 0 errors and 3 escaping links skipped.

| Operation | Measured | Agreed limit | Result |
| --- | --- | --- | --- |
| Discovery of `~/Munka`, from root approval to final result | 3,097 ms, repeated at 3,079 ms | 5 s | Pass |
| Manual refresh of all 8 registered projects | 3.9 / 4.2 / 4.1 ms (three runs); maintainer: "almost instant" | 1 s | Pass |

The maintainer agreed to the 5 s discovery limit. They judged refresh "almost instant", and the 1 s limit proposed by the implementer is recorded against that measurement. Both operations meet their limits when repeated on the same workspace.

**Observations for later slices.** Discovery time is dominated by dependency and virtual-environment trees, such as `.venv` and `node_modules`. FR-001 forbids pruning them, so faster discovery would require a spec change. Running `:SpecForge` inside Herdr's Neovim was not exercised in this slice. Feature 003 should test it.

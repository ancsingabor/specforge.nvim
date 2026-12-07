# Validation guide: UX Improvements (008)

## Offline (sandboxed, as before)

```sh
tests/offline.sh
```

All six suites must pass. The new checks are U1–U5 ([research](research.md#r8--tests-lean)):

- `tests/agents.lua`: U1 dashboard styles and override, U2 the Herdr workspace name.
- `tests/inbox.lua`: U3 question and agent-text styles, and the dashboard excerpt.
- `tests/workspaces.lua`: U4 the start line is typed; U5 the start line is copied (no template, blocked agent, send error, `A` types nothing).

## Live (isolated Herdr, never the maintainer's session)

```sh
tests/herdr_live.sh
```

Q-live-008 types a line with no keys into a shell pane, reads the pane, and checks that the line is there and was not run.

## Dogfooding (maintainer with Claude, on `~/Munka/sf-dogfood`)

Point the Neovim config at this worktree and restart Neovim (Herdr sessions persist).

1. **T5 / SC-001.** Make an agent ask a long question (blocked and waiting). Open the inbox. Can you tell at once where the question starts and ends? Are the judge lines and keys plain?
2. **F3 / SC-002.** Press `n` → "Start with agent". Herdr shows the new workspace. Is `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> ` waiting in Claude Code's input, not submitted? Type a description and press Enter. Note whether a folder-trust menu appeared. If it did, the line must have been copied instead, with a message.
3. **`A`.** Add an agent to an existing feature. Nothing is typed.
4. **F1 / SC-004.** With agents in several states, find blocked and waiting at a glance. Run `:colorscheme default`: the colours stay readable. Run `:hi SpecForgeAgentWorking guifg=#ff00ff` and check the override.
5. **F2 / SC-005.** Run an agent in the repo-parent workspace. Its row shows `· Herdr: <name>`. A feature's own agent shows nothing extra.

Record the findings in `verification.md`, then Review 1 and Review 2 (two at most).

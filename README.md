# SpecForge

SpecForge is a Neovim plugin that shows your [Spec Kit](https://github.com/github/spec-kit)
projects, their features and phases, and the local coding agents running in
[Herdr](https://github.com/herdrdev/herdr), in one dashboard. An inbox collects the agents
that are waiting for an answer or blocked, so you can reply from Neovim without hunting
through terminal panes.

## Features

- **Dashboard**: discovers Spec Kit projects in folders you approve and shows each feature's
  phase, grouped as Git lays them out (main checkout, then its worktrees).
- **Reader and file brief**: opens a feature's `spec.md` or `plan.md` read-only, with a
  1–2 minute plain-English brief of the whole file that links back to the source.
- **Highlight explanations**: `K` explains a word, a phrase or a short passage in context,
  in a helper language of your choice (Hungarian by default).
- **Vocabulary**: words you looked up are collected into a list for learning.
- **Herdr agents**: the agents working on each feature, their live state (working, idle,
  blocked, done), and a key that focuses an agent's pane.
- **Feature workspaces**: start a feature as one Git worktree, one Herdr workspace and,
  optionally, an agent.
- **Inbox**: every blocked agent's question in one list, answered from Neovim, with an
  append-only audit trail.
- **Waiting agents and reply rules**: agents that finish a step and ask something appear in
  the inbox; an opt-in AI judge can apply a reply rule you approved, or ask you.
- **Model usage**: the tokens of SpecForge's own model calls (brief, explanations, judge),
  for today, the last 7 days and all time, by kind of call and by project, kept locally.
- **Styles**: colours for agent states and active features, configurable through named
  highlight groups.

## Requirements

- Neovim ≥ 0.12 (tested with 0.12.2)
- [Herdr](https://github.com/herdrdev/herdr) TUI 0.9.5, for the agent features
- Spec Kit 1.4.0, in the projects you want to see
- git
- macOS (the only platform tested so far)
- Optional: a model provider command for the explanations, the brief and the judge. The
  built-in preset is the `claude` CLI; any local command that follows the provider
  contract works (see `specs/002-semantic-spec-reader/` and `specs/003-refine-summarization/`).

## Install

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ "ancsingabor/specforge.nvim" }
```

Or manually, as a Neovim package:

```sh
git clone https://github.com/ancsingabor/specforge.nvim \
  ~/.local/share/nvim/site/pack/specforge/start/specforge
```

## Usage

- `:SpecForge` opens the dashboard.
- `:SpecForgeVocabulary` opens the vocabulary list.
- `:SpecForgeUsage` shows the tokens SpecForge's own model calls used.

Keys in the dashboard:

| Key | Action |
| --- | --- |
| `j` / `k` | move |
| `Enter` | expand a row, or open a file |
| `a` | add a project folder; on a dimmed worktree, register it |
| `D` | register all of a project's dimmed worktrees |
| `d` | discover projects |
| `r` | refresh: re-read the registry, every project and Herdr |
| `x` | remove a project |
| `n` | new feature |
| `w` | open the feature in its workspace |
| `A` | start an agent |
| `X` | close a workspace |
| `f` | focus an agent's pane in Herdr |
| `i` | inbox |
| `L` | audit trail |
| `R` | reply rules |
| `U` | model usage |
| `v` | vocabulary |
| `?` | colour legend |
| `q` | close |

Open SpecForge tabs stay in sync: a project or worktree registered or removed in one of them
shows up, or goes away, in every other one within a few seconds, and the judge follows. Showing
a dashboard again (switching back to its tab or buffer) and `r` re-read the registry, the
projects and Herdr. Data that may be old shows its age (`observed 17 h ago`) in the
`SpecForgeStale` highlight group, which links to `DiagnosticWarn` by default.

Worktrees of a registered project that are not registered yet, and have their own feature
(their branch or Spec Kit's current feature), show dimmed under the project. `a` on one
registers it and `D` registers all of them, each after a confirmation. `A` on a feature
without a workspace opens the workspace and starts the agent in its first pane, after one
confirmation. On a feature with a workspace, `A` starts the agent in the first pane when that
pane is an idle shell with nothing typed, and otherwise in a new tab. The idle check accepts a
prompt that ends with one of `$ % # > ❯ ➜ λ`; set `vim.g.specforge.prompt_chars` (a list of
strings) for another prompt.

Keys in the read-only spec and plan view: `K` explains the word under the cursor or the
highlighted text (`v` or `V`), `gK` explains again, `gs` opens the file brief and `gS`
regenerates it.

Configuration lives in `vim.g.specforge` (for example the helper language, the agent to
start, the inbox and the judge). See the examples in
`specs/005-feature-workspaces/quickstart.md` and `specs/007-waiting-agents/quickstart.md`.

The judge's facts tell the task state apart: no feature folder yet, no `tasks.md` yet, no
tasks, `3/8 done`, all done, or a `tasks.md` that could not be read. After `m` in the inbox
saves a rule, `Send '<reply>' to <agent> now?` lets you answer that agent with the rule's reply
at once (as your own reply, recorded with the rule); `Not now` leaves this turn alone. Saving,
editing, turning off or deleting a rule, in any SpecForge tab, judges the waiting items it
covers again once. A waiting item outside every registered project shows
`judge: off (project unknown)`. In the rules view (`R`), the starter rule shows as
`S1 (built-in)`, `D` on it offers to disable it instead, and `S` restores it. Saving a rule
that overlaps another shows both before `Save anyway`. The judge also gets the agent adapter's
reading of its input box (the `claude` preset reads it; other adapters report it as unknown),
so a reply already sent is not taken for unsent input.

## Using SpecForge with Herdr

Herdr has two front ends, and SpecForge has one integration for each:

- **The Herdr TUI** → the [Herdr plugin](herdr-plugin/README.md). This is the full
  integration: the agent view, the inbox, answering, the judge and feature workspaces. One
  key opens SpecForge's dashboard in its own tab, one tab per project:
  `herdr plugin install ancsingabor/specforge.nvim/herdr-plugin`.
- **The Herdr app** → the [mod](herdr-app/RECIPE.md). It opens the dashboard in a pane;
  Herdr-app agents show in it read-only.

If you use the TUI, choose the plugin. Choose the mod only for the app.

## Model usage

SpecForge records each of its own model calls (the file brief, word and passage
explanations, and the judge) when the call ends: when it started, the project, the kind of
call, whether it succeeded, timed out, failed or was cancelled, and the input, output,
cache-read and cache-write token counts the provider reported. Coding agents in Herdr are
not counted.

- `:SpecForgeUsage`, or `U` on the dashboard, opens the totals for today, the last 7 days
  and all time, by kind of call and by project. `r` re-reads, `q` closes.
- The dashboard header shows today's calls and input and output tokens.
- A count the provider did not report is unknown, never zero: it shows as `—`, and the
  number of calls with unknown tokens is shown next to every total they affect.
- Records live in `stdpath('state')/specforge/usage/v1.jsonl` and never leave your machine.
  They hold counts and metadata only: never prompt text, file contents, file paths
  (only the project folder), model output or error text.
- `C` in the usage view deletes every record after you type `clear`.

**Provider usage field.** The `claude` preset reports usage from its JSON output with no
setup. Any other provider command may add an optional top-level `usage` object to the JSON
it prints, either next to the result fields or in a `{"type":"result", …}` wrapper:

```json
{"meaning": "…", "equivalent": "…", "undetermined": false,
 "usage": {"input_tokens": 120, "output_tokens": 40,
           "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0}}
```

Every key is optional and other keys are ignored. A value that is not a whole number from
0 to 2^53 counts as unknown, never zero, and a malformed `usage` never makes a call fail.
See `specs/013-specforge-internal-token-counter/contracts/provider-usage.md`.

## Status

Early and single-maintainer. SpecForge is developed with Spec Kit itself: each change is a
slice with its specification, plan, tasks and verification record in `specs/`.

## Licence

Apache License 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE). Files generated by
Spec Kit are MIT-licensed; see [`THIRD_PARTY.md`](THIRD_PARTY.md).

SpecForge is an independent project, not affiliated with or endorsed by Herdr or Spec Kit.

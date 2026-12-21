# UX Design: Readable UI and In-App Help

**Feature** 019-readable-ui-and-help · [Specification](spec.md) · [Plan](plan.md) · [Research](research.md) · [UI contract](contracts/ui.md)

This is the design plan: subject, tokens, layout and principles. It also records the review against the brief and the generic defaults this design avoids. Colours are proposals: the maintainer picks the final values in dogfooding (spec, Assumptions).

## Subject, audience, job

- **Subject**: a coordinator for coding agents, living in a Neovim tab inside Herdr, next to the agents' own tabs.
- **Audience**: a developer who runs several agents on Spec Kit features and checks in on them between their own edits. They are fluent in Neovim and Herdr, and glance rather than read.
- **Primary job**: *show what needs me, and let me answer it without leaving the keyboard.* Everything else (projects, phases, rules, usage) is context for that job.

That job sets the one place to spend boldness: **the decision the developer must make**, which is the agent's question with its options. Everything else stays quiet.

## What Neovim gives us, and what we use

| Neovim means | Used for | Not used for |
| --- | --- | --- |
| Named highlight groups with `default = true` | every style; a developer's override wins | hex values outside `ui.lua` |
| Extmarks: `hl_group` ranges | state words, keys, rule IDs, tab names | anything chosen from agent text (008 FR-010) |
| Extmarks: `line_hl_group` (whole line, to the window edge) | the question band | other blocks: one band per screen |
| Extmarks: `virt_text`, `virt_text_pos = 'inline'` | the band's left bar `▌` and the judge rule `│`, kept out of the buffer text so copying a question gives the agent's words | separators: tests and copying need them as real lines (research R6) |
| Floating window with border and title | the `?` help page | dialogs, which stay `vim.ui.select` so the developer's UI plugin styles them |
| `WinResized` / `VimResized` | rendering separators and wrapping again at the new width | — |
| Buffer-local keys `]]` / `[[` | jumping between help parts | — |
| `ColorScheme` | defining every group again, as 008 does | — |
| Window-local `nowrap` | immunity from global `wrap` / `linebreak` / `showbreak` (LazyVim) | soft wrap: SpecForge wraps by itself (research R6) |

## Tokens

### Colour roles (the `herdr` preset, dark background)

Values are Herdr's default `catppuccin` theme tokens (research R1), named by role. A light background uses the `catppuccin-latte` values of the same tokens. The `colorscheme` preset links each role to a standard group instead ([contracts/ui.md](contracts/ui.md)).

| Role | Herdr token | Dark value | Used by |
| --- | --- | --- | --- |
| Ink | `text` | `#cdd6f4` | SpecForge's own words, project names (bold) |
| Quiet | `overlay0` | `#6c7086` | rules `────`, artifact rows, dim tags (`built-in`, `[by tag]`) |
| Agent voice | `subtext0` (italic) | `#a6adc8` | agent output before the question |
| Band | `surface0` background | `#313244` | the question band |
| Signal | `mauve` | `#cba6f7` | the band's bar `▌`, `[key]` brackets and letter |
| Judge voice | `teal` | `#94e2d5` | the judge rule `│`, `judge`/`auto` words, the judge header |
| Herdr places | `blue` (workspace, bold), `blue` (tab), `subtext0` (pane) | `#89b4fa` / `#89b4fa` / `#a6adc8` | workspace row / the agent row's `tab 2 "…"` / the agent's pane name (to confirm against Herdr side by side, quickstart D1) |
| Reply | `green` (normal weight) | `#a6e3a1` | replies sent (audit, "Judge replied") |
| States | `green`, `yellow`, `red`, `peach` | as theme | `confirmed`, waiting `?`, blocked `!`, stale age |

Only two hues carry meaning beyond state: **signal** (mauve) means "you can act here", and **judge** (teal) means "the judge said this". Workspace, tab and pane use Herdr's own hues, so they read as Herdr's things.

### Type

A terminal has one typeface, so hierarchy comes only from weight, case and position:

- **Bold**: project names, separator titles, the `[key]` letter. Nothing else.
- **Italic**: agent output (agent voice) and nothing else, so italic always means "the agent's words, not SpecForge's".
- **Sentence case** everywhere: separator titles are `Projects`, `Inbox (2)`, `Judge`, `Agent output`, never `PROJECTS`.
- Words already in caps (`OUTDATED —`, `UNCERTAIN —`, `ERROR:`) are behaviour text from earlier slices and stay as they are. This slice only colours them, in the warning style.

### Spacing

- One empty line before and after each separator, and nowhere else between parts.
- Indent steps of 4 columns for tree depth (as today), and 2 columns inside a part.
- A hanging indent of 2 more columns for wrapped continuation lines (questions, judge lines, facts).

## Layout

Wireframes at 100 columns. `▌` and `│` are inline virtual text, not buffer text. `░` marks the band's background.

### Dashboard

```text
SpecForge — Spec Kit projects (read-only)
[j/k] move  [Enter] open  [n] new feature  [w] workspace  [A] agent  [X] close ws  [f] pane
[i] inbox  [L] audit  [R] rules  [U] usage  [a] add  [d] discover  [r] refresh  [x] remove  [?] help
Herdr 0.9.5 · live · 6 agents   ·   judge: here (show for specforge, auto for sf-pomo)
SpecForge model calls today: 3 · 1.2k tokens

──── Inbox (2) ─────────────────────────────────────────────────────────────────────────────

  ? claude · specforge / 019-readable-ui-and-help · 3 min
▌░Which layout do you want for the help page? A, B or C░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░
  Judge replied to claude (002-weekly-report) with S1 built-in · 2 min ago

──── Projects ──────────────────────────────────────────────────────────────────────────────

▾ specforge  ~/Munka/specforge  main  · agents: 1 waiting, 2 idle
    Constitution (project)  .specify/memory/constitution.md  present
    ▾ 019-readable-ui-and-help  Plan — evidence complete · observed 10:02 · agents: 1 working
        Spec (spec.md)               present
        Plan (plan.md)               present
        workspace "019-readable-ui-and-help" · ~/Munka/specforge.worktrees/019… · complete
        claude · tab 2 "stats impl" · working  [by tag]
    ▸ 018-judge-and-rules-correctness  Implement — … · agents: none
    ▸ 020-help-tour  not registered · [a] register  [D] register all
▸ bibref  ~/Munka/bibref  main  · agents: 1 idle

──── Messages ──────────────────────────────────────────────────────────────────────────────

  10:04  Registered ~/Munka/specforge.worktrees/019-readable-ui-and-help
```

Notes:

- The header has no separator above it, since it is the top of the view. The inbox comes before the projects because it is the job.
- The project row is bold ink, the feature row is ink (`SpecForgeFeatureActive` while an agent is live), artifact rows are quiet, the workspace row is Herdr blue in bold, the agent's `tab 2 "stats impl"` is Herdr blue, and the state word keeps its 008 colour.
- A dimmed worktree not registered yet (017) uses the quiet colour with a dotted `▸` and carries its own key hints, so the action sits next to the thing it acts on.

### Inbox, a clarify-style item (P9, the one loud element)

```text
Inbox — 2 waiting
[j/k] select  [1-9] answer  [t] reply  [y] accept  [m] rule  [s] skip  [f] pane  [L] audit  [q] close

> ? claude · specforge / 003-clarify · 3 min
  ? claude · sf-pomo / 002-weekly-report · 1 min

──── Question ──────────────────────────────────────────────────

Waiting for a reply · read by the claude adapter
▌░Question 1: Where does in-app help live?░░░░░░░░░░░░░░░░░░░░░░
▌░| Option | Answer                         |░░░░░░░░░░░░░░░░░░░░░░
▌░| A      | On the ? page                  |░░░░░░░░░░░░░░░░░░░░░░
▌░| B      | In a separate :SpecForgeHelp   |░░░░░░░░░░░░░░░░░░░░░░
▌░Recommended: A, because it is one key from the dashboard.░░░░░░
▌░You can reply with a letter, "yes" for the recommendation, or…░
▌░  your own short answer.░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░

──── Judge ─────────────────────────────────────────────────────

│ show · asks you — no rule fits
│ reason (derived): This is a spec decision with options; no
│   rule covers choosing between them.
│ suggested kind (derived): choosing between clarify options
│ facts: no tasks.md yet · input box empty

[t] reply  [y] accept  [m] rule  [s] skip  [f] pane

──── Agent output (not stored) ─────────────────────────────────

  ⏺ Read spec.md (212 lines)
  ⏺ Searched for "help" (4 files)
```

- **The band is the only full-width background in the view.** The bar `▌` in the signal colour marks its left edge, so the band still reads as a block when a colourscheme's `Visual` is faint, or with `notermguicolors`.
- The judge block has no background. A thin rule `│` in the judge colour and a 2-column indent make it a frame. Its labels (`reason (derived):`) are quiet, and its content is ink, so the reason reads as text and not as decoration.
- The keys come after the judge, because the judge's proposal is what `y` accepts.
- The agent output comes last and is italic agent voice: context, not decision.

### Audit (P19)

```text
──── specforge ─────────────────────────────────────────────────────────────────────────────

? 10:22:41  specforge / 002-weekly-report  claude  "T005 is done. Shall I continue…" → "Yes, continue…"  auto · S1 built-in  confirmed
? 10:31:07  specforge / 003-clarify  claude  "Where does in-app help live?" → "A"  not confirmed
```

Rows stay one line each, as today: they are a list to scan, and `m` acts on the row under the cursor. The quoted question is in the question style without the band, the reply is green, `auto`/`judge` are teal, `S1` is followed by a quiet `built-in`, `confirmed` is green and `not confirmed` / `refused` are in the warning colour.

### Rules (P17)

```text
──── Built-in ──────────────────────────────────────────────────

  S1  built-in  on   Yes, continue with the next task in tasks.md.
                     kind: the agent finished a task and asks to continue

──── All projects ──────────────────────────────────────────────

  S2  on   …

──── specforge ─────────────────────────────────────────────────

  P1  off  …
```

### Help page (`?`, P4)

```text
╭─ SpecForge help ─────────────────────────────────────────────────────────────╮
│ [q] close  []]] next part  [[[] previous part                                │
│                                                                              │
│ ──── Quick start ──────────────────────────────────────────────────────────  │
│                                                                              │
│ 1  Register each project once: [a] on its folder in the dashboard, or [d]    │
│    on a parent folder to find several. Worktrees made outside SpecForge      │
│    show dimmed under their project: [a] registers one, [D] all of them.      │
│ 2  Start each new feature with [n], then choose Start with agent.            │
│ 3  Come back to a feature with [w] (its workspace) or [A] (an agent; it      │
│    opens the workspace first when there is none).                            │
│ 4  Answer agents in the inbox: [i], then [t] reply, [y] accept the judge's   │
│    proposal, or a number. Turn the judge on per project in vim.g.specforge   │
│    (show, or auto); save answers as reply rules with [m], see them with [R]. │
│                                                                              │
│ ──── Keys ─────────────────────────────────────────────────────────────────  │
│ Dashboard   [j/k] move  [Enter] open  [n] new feature  …                     │
│ Inbox       [j/k] select  [1-9] answer  [t] reply  …                         │
│ …                                                                            │
│ ──── Colours ──────────────────────────────────────────────────────────────  │
│ ──── Words ────────────────────────────────────────────────────────────────  │
│ complete      worktree, workspace and feature tag are all there              │
│ missing: …    what [w] would still create                                    │
│ [by tag]      placed by the workspace's feature tag, which n and w set       │
│ S1 built-in   the starter rule; [S] in the rules view brings it back         │
╰──────────────────────────────────────────────────────────────────────────────╯
```

The quick start's numbers are a real sequence. Inside the help, keys use the same `[key]` style as everywhere else, so the page also teaches the hint style.

## Principles

1. **Structure is information.** A separator appears only where the part changes meaning, and its title names the part in plain words. No ornamental rules, and no labels above labels.
2. **One loud thing per screen.** The question band is the only background; everything else is weight, quiet grey or a thin rule.
3. **You can tell who is speaking.** SpecForge speaks in ink, the agent in italic (or inside the band when it asks), and the judge behind a teal rule. Every line belongs to exactly one voice.
4. **Same thing, same look.** A state word, a rule ID, a key or a tab looks the same in the dashboard, inbox, audit, rules and help.
5. **Narrow is a first-class width.** Everything is computed at the current width and rendered again on resize. Questions and judge lines wrap and are never cut.

## Review against the brief and the generic defaults

- **Separators `──── Title ────`**: the brief asks for them. Titles are kept in sentence case, and the rule runs to the window edge so it reads as a boundary, not a label.
- **Middle dots `A · B · C`**: a known generic tell, but they have been SpecForge's row vocabulary since 001, and Herdr uses the same convention. Consistency wins, and no new dot-joined strings are added except where a row already has them.
- **Changed after the first pass**: (1) A box frame (`╭ … ╮`) around the question, echoing Claude Code's input box, was dropped. Box borders break at narrow widths and on wrapped lines, and they get copied with the text. The left bar plus the band gives the frame without either problem. (2) A background for the judge block too was dropped: two bands compete, against principle 2. (3) Coloured section titles (one hue per part) were dropped: hue is reserved for meaning (act, judge, Herdr places), and titles are bold ink. (4) A separate "Keys" separator in each inbox item was dropped: the key line closes the decision part, and a title would only add height.
- **Mirror check (one thing removed)**: a dimmed "recently answered" list under the inbox was considered and cut. The dashboard's "Judge replied …" lines and the audit view already show it.

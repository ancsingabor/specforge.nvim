# Refinement after the 2026-12-19 playground session

This document turns the 19 findings (P1–P19) from the maintainer's real-situation test into
four slices. It holds the plan, the order, and one `/speckit-specify` input per slice. The full
findings table is in the appendix, so this document stands on its own after the throwaway
playground is deleted.

The session used real Claude agents on two throwaway Spec Kit projects
(`~/Munka/sf-playground`, `~/Munka/sf-pomo`), four feature workspaces, the inbox, and the AI
judge in both show and auto mode. How to recreate it: [`docs/demo/playground-demo.md`](../demo/playground-demo.md).

## Why `/speckit-specify` inputs and not `/speckit-implement` prompts

`/speckit-implement` works from a `tasks.md`, and none of these slices has one yet. Each slice
follows the usual path: `/speckit-specify` with the input below → `/speckit-clarify` →
`/speckit-plan` → `/speckit-tasks` → `/speckit-analyze` → `/speckit-implement` → dogfooding
(with the demo) → Review 1 and Review 2 (constitution VI: lean verification, two reviews at most).

## The four slices and their order

| Slice | Findings | Size | Main files (expected) |
|---|---|---|---|
| **A. Projects stay in sync across tabs** | P14 (blocker), P13 | S | `dashboard.lua` (state, refresh), `watch.lua`, `registry.lua` |
| **B. Judge and rules correctness** | P11, P15, P16, P17 (behaviour), P18 | M | `policy.lua`, `rules.lua`, `judges/ai.lua`, `adapters/`, `inbox.lua` (rule flows), `observer.lua` (facts) |
| **C. Starting work on any feature** | P2, P5 | S–M | `workspaces.lua`, `dashboard.lua` (tree rows, `A`) |
| **D. Readable UI and in-app help** | P1, P3, P4, P6, P7, P8, P9, P10, P12, P17 (marking), P19 | L | `ui.lua`, the render code of `dashboard.lua`, `inbox.lua`, `audit.lua` and the rules view, `README.md` |

**Wave 1, in parallel (one worktree each): A, B, C.**
- They touch mostly different modules. A changes the dashboard's state and refresh, B the
  judge, the rules and the inbox's rule flows, and C workspaces and the `A` key.
- A and C both edit `dashboard.lua`, in different functions (A: `reload_membership`/refresh,
  C: `tree()` and `start_agent`). Expect small merge conflicts at most. Merge A first, because
  it is the blocker.

**Wave 2: D, after A, B and C are merged.**
- D restyles every view, including the lines that A (a stale-data marker), B (`judge: off
  (project unknown)`, built-in rules) and C (unregistered worktree rows) add.
- Its `?` help page documents the final workflow, which C changes (`A` in one step, worktrees
  listed automatically).
- Built after them, D styles each line once.
- If D's spec grows too big, split it in two, in this order: D1 is the visual system (P1, P3,
  P7, P8, P19); D2 is the words and the help (P4, P6, P9, P10, P12, P17 marking).

**Alternative: one slice at a time (A → C → B → D).** Use this to dogfood each slice and build
the next one with the latest SpecForge:
1. **A first.** It fixes the blocker, and every later test depends on all tabs and the judge
   seeing the same projects.
2. **C next.** It makes setting up each later test cheap: worktrees are listed by themselves,
   and `A` starts an agent in one step.
3. **B third.** Its tests need several agents and the judge in show and auto mode, which A and
   C now make easy.
4. **D last,** as in the parallel plan: it styles the lines A–C added, and its `?` page
   documents the final workflow.

Recreate the demo playground ([`docs/demo/playground-demo.md`](../demo/playground-demo.md))
once, after A. Run the checks of each slice as it lands; the checks of slices not built yet are
expected to fail.

**Numbering.** `/speckit-specify` assigns the numbers; these will be 016–019. VISION.md now
lists Evidence Hooks as 016. The first slice to merge renumbers it, as before.

**Not grouped elsewhere.** P11 (facts wording) and P18 (the judge misreading the input box)
change what the judge is told, so they sit in B rather than in the UI slice.

---

## Slice A — Projects stay in sync across tabs

Use this input with `/speckit-specify`.

```text
Projects stay in sync across SpecForge tabs (refinement after the 2026-12-19 playground; findings P14, P13).

Context: since 014 the Herdr plugin opens one SpecForge tab per project, each running its own
Neovim, and the maintainer decided on 2026-12-19 to keep it that way. Only one of those Neovims
runs the judge (judgelock). In the playground session, a worktree registered in one tab
(002-weekly-report) stayed unknown in another: its agent showed as "feature unknown", it was
counted in "1 outside registered projects", the judge never ran for it, and sf-pomo's auto mode
never applied. Cause (code reading): a dashboard re-reads the registry only when it opens and
after its own actions; `r` does not, and other Neovims never hear of the change. Separately, a
tab left in the background overnight showed yesterday's "observed" times and out-of-date agent
counts when shown again.

User stories:
- P1: When I register or remove a project or worktree in any SpecForge tab, every other tab and
  the judge see the change within a few seconds, with no restart.
- P1: When I come back to a SpecForge tab that was in the background, it shows current project
  data and agent states, or marks clearly what is old.
- P2: `r` always re-reads everything: the registry, the projects and Herdr's state.

Requirements:
- The registry is re-read on `r`, when a SpecForge buffer or tab is shown again, and when the
  registry folder changes (a file watcher, debounced). The judge works on the same, current
  list.
- Project reads and the Herdr snapshot are refreshed when a tab is shown again. If a refresh
  fails or is still pending, the age is shown (for example "observed 17 h ago" in a warning
  style) instead of an absolute time that looks current.
- If agent counts stay wrong after `r`, the cause is found and fixed: it would mean the live
  Herdr subscription of a background Neovim is broken.
- No extra subprocesses while Herdr is absent (001/005 rules). Reads stay read-only.

Acceptance:
- Register a worktree in tab 1; within 5 s tab 2 lists it, its agent maps to its feature, and
  the judge applies that project's mode.
- Remove a project in tab 2; tab 1 drops it without a restart.
- Leave a tab in the background, change agent states and files, show the tab again: current
  data, or a visible age marker.

Out of scope: one shared tab for all projects (rejected on 2026-12-19); the UI styling of the
marker (slice D picks the colour; this slice names the highlight group).
```

---

## Slice B — Judge and rules correctness

Use this input with `/speckit-specify`.

```text
Judge and rules correctness (refinement after the 2026-12-19 playground; findings P11, P15, P16, P17, P18).

Context: in the playground session the auto judge worked end to end (S1 answered "T005 is done.
Shall I continue with T006?" by itself, confirmed). But the session showed five gaps in what the
judge is told and in how rules are made:
- The facts said "next task none (tasks.md has no unchecked task)" both for a feature with no
  tasks.md and for one with all tasks done (P11).
- `m` on an item whose project was unknown offered only "All projects", silently. It prefilled
  the rule kind with the literal question, so the shared rule matched almost nothing and
  duplicated S1. The item showed no judge line at all (P15).
- After a rule was saved from a waiting item (with `m` or the offer after `t`), the item kept
  waiting: no re-judge, nothing sent (P16).
- The maintainer deleted the starter rule S1 without noticing it was the built-in one, and the
  app had no way to bring it back. S1 is created only when the shared rules file does not
  exist (P17).
- The judge's reason claimed "'yes go on' is typed in the input box but doesn't look
  submitted". The box was empty: the judge mistook the developer's previous, already sent
  message for pending input (P18).

User stories:
- P1: The judge's facts and the inbox tell "no tasks.md yet" from "all tasks done (8/8)", and
  show progress ("3/8") when tasks remain.
- P1: Saving a rule from a waiting item also deals with that item: after saving, I'm asked
  "Send '<reply>' to this agent now? [Send] [Not now]". When rules change, the judge looks again
  at items still waiting.
- P1: An item whose project is unknown says so ("judge: off (project unknown)"). `m` on it
  explains why only the shared list is offered, or refuses until the project is known.
- P2: The starter rule is marked as built-in. Deleting it asks first and offers to disable it
  instead. A "restore starter rules" action brings it back.
- P2: The rule kind is prefilled with a general description (the judge's suggested kind), never
  the literal question. Saving warns when the new rule overlaps an existing one (for example
  S2 vs S1).
- P2: The judge is given the adapter's own reading of the input box (empty or not; the claude
  preset already detects it, see 008 `start_ready`) as a fact, and trusts it over its own
  reading of the screen.

Requirements:
- Facts distinguish: no tasks.md; tasks.md with N of M done and a next task; all done. The judge
  prompt gets the same distinction.
- The "send now" step after saving goes through the same confirmation and delivery checks as a
  developer reply (006/007: state, completion seq, screen check, audit record before sending).
  It is recorded as authorized by the developer.
- Re-judging after a rule change runs only on items still waiting, once per change, and keeps
  the 5-in-a-row limit and every 007 safety check.
- Restore re-adds S1 with its original kind and reply. It never overwrites the developer's
  rules.
- Agent-agnostic: the input-box fact comes from the adapter; adapters that can't tell report
  "unknown".

Acceptance:
- 003-like (no tasks.md) and 001-like (8/8 done) items show different facts, and the judge
  prompt differs to match.
- Save a project rule with `m` on a waiting item, choose Send: it is delivered once, and the
  audit shows it. Choose Not now: nothing is sent, and the next matching turn uses the rule.
- An unknown-project item shows "judge: off (project unknown)", and `m` explains the shared-only
  choice.
- Delete S1: it asks first and offers disable. Restore brings S1 back.
- With the input box empty and an earlier reply visible on screen, the judge does not report
  pending input.

Out of scope: colours and layout of these lines (slice D); new judge back ends.
```

---

## Slice C — Starting work on any feature

Use this input with `/speckit-specify`.

```text
Starting work on any feature (refinement after the 2026-12-19 playground; findings P2, P5).

Context: `n` → "Start with agent" does everything in one step for a new feature. But in the
playground session, existing work needed manual steps:
- Worktrees created outside SpecForge (plain `git worktree add`, or by an agent) were invisible
  under their registered project. The project even said "No features: no feature folders under
  specs/." while its worktrees held three features. The maintainer had to run `d` on the
  `.worktrees` folder (P2).
- On an existing feature, `w` opened a workspace with a blank shell tab, and `A` then added a
  second tab for the agent. `A` without a workspace refused ("press w first") (P5). No earlier
  decision required that: 005 FR-007 covered only features with a workspace, and 008 only made
  the refusal visible.

User stories:
- P1: Under a registered project I see its Git worktrees that hold Spec Kit features even if
  they are not registered yet, dimmed. One key registers the one under the cursor, and another
  registers all of them.
- P1: `A` on a feature without a workspace opens the workspace and starts the agent in its first
  pane, in one step, after one confirmation.
- P2: `A` on a feature whose workspace's first pane is an idle, empty shell starts the agent in
  that pane instead of adding a tab. A second `A` still adds a tab, for a second agent.
- P2: The main checkout's "No features" line no longer misleads when its worktrees below hold
  features (reworded, or hidden).

Requirements:
- Listing unregistered worktrees reads Git only (`git worktree list`, read-only), never opens
  or registers anything by itself, and never reads folders outside the registered project's
  worktree list (constitution: only approved folders are read). Registering asks for
  confirmation, as `a` does.
- `A` keeps the 008 decision: a blank agent, with no start line typed. Only `n` types the
  `/speckit-specify` line.
- "Idle, empty shell" is decided by the adapter or Herdr's state. When in doubt, a new tab is
  used, so nothing typed is ever lost.
- One action at a time (006); every step is recorded in `actions.jsonl` as in 005.

Acceptance:
- Create two worktrees with plain git under a registered project: both appear dimmed; register
  one, then all.
- `A` on a feature without a workspace: one confirmation, one workspace, the agent in its first
  pane, no blank tab.
- `A` again on the same feature: a second tab with a second agent.

Out of scope: styling of the dimmed rows (slice D); the help text that explains this (slice D,
`?` page).
```

---

## Slice D — Readable UI and in-app help

Use this input with `/speckit-specify`, after A, B and C are merged.

```text
Readable UI and in-app help (refinement after the 2026-12-19 playground; findings P1, P3, P4, P6, P7, P8, P9, P10, P12, P17, P19).

Context: the maintainer's real-situation test found that SpecForge works but is hard to read.
Parts of each view run together; projects, features, workspaces, tabs and agents look alike; the
inbox hides the decision the developer must make; key hints use two styles; Herdr's raw IDs
appear where Herdr's visible terms should; and there is no quick start.
Decisions already made by the maintainer:
- The style to follow is the spacing and separation of Herdr / Claude Code: an empty line
  between blocks, and a shaded band or frame for the important block. Colours are chosen
  together during dogfooding.
- In-app help goes on the `?` page: the quick start first, then keys, then the colour legend.
- Keep one SpecForge tab per project, and show which one runs the judge.

User stories:
- P1 (P1, P7): Every view (dashboard, inbox, audit, rules, usage) separates its parts with
  titled separator lines (for example "──── Projects ────", "──── Messages ────",
  "──── Judge ────", "──── Agent output ────"), with one empty line of breathing space around
  each.
- P1 (P9): In the inbox, the agent's question and its options and recommendation stand out
  together. They are not shown as dim "recent output".
- P1 (P4): The `?` page starts with a short quick start: (1) once per project, `a`, or `d` on a
  parent folder; (2) each new feature, `n` → Start with agent; (3) come back with `w`, or `A` on
  any feature; (4) answer agents from the inbox (`i`, `t`, `y`), with the judge in show or auto
  mode and reply rules (`m`, `R`). Below it: all keys, then the colour legend, then what
  "complete", "missing: …", "[by tag]" and built-in rules mean. The README gets the same quick
  start.
- P2 (P3): Each kind of row has its own look: project, feature, phase file, workspace, tab,
  pane/agent. Workspace, tab and pane follow Herdr's colours by default, so the same thing looks
  the same in both.
- P2 (P8): One key-hint style everywhere, "[key] action", with the same words for the same
  action, drawn by one shared helper. The key part is coloured apart from the action word.
- P2 (P6): Feature rows use Herdr's visible terms: the agent's tab ("tab 2", plus its name when
  renamed, for example tab 2 "stats impl"), with raw IDs (w1H, w1H:p2) dimmed or dropped.
- P2 (P10, P19): The judge's reason, suggested kind and facts wrap with a hanging indent and are
  never cut. The judge block has its own colour and indent. Audit rows use the same colours as
  the inbox (question, reply, judge/auto, confirmed vs refused) and name the rule used (S1, P1).
- P2 (P12): The judge tab's header says "judge: here (show for X, auto for Y)"; the other tabs
  say where the judge runs ("judge: in the specforge tab").
- P3 (P17): Built-in rules look like a system default, not a developer addition: their own
  style or a dim "built-in" tag, listed first under a "──── Built-in ────" separator, and
  marked the same wherever a rule is named (inbox judge line, audit).

Requirements:
- All styles are named highlight groups with defaults (008 `ui.lua`), so they stay
  configurable. Herdr-like defaults are presets; the core stays tool-agnostic.
- Planning checks: whether Herdr's theme colours can be read or only matched by hand; whether a
  tab renamed by hand shows in the snapshot pane `label` (014 relies on `label = SpecForge`
  after `tab rename`).
- Wrapping and separators keep working in narrow windows and with LazyVim. Nothing is cut that
  007 or 008 made whole.
- Existing suites keep passing; snapshot-style render tests are updated, not deleted.

Acceptance:
- In each view the parts are told apart at a glance (maintainer's verdict in dogfooding).
- In a clarify-style item the options table is as visible as the question.
- The `?` page opens on the quick start. A new user can register a project and start an agent
  from it alone.
- Judge tab and non-judge tabs say where the judge runs.

Out of scope: new behaviour (slices A–C); one shared SpecForge tab (rejected).
```

---

## Appendix: the findings (P1–P19, as recorded on 2026-12-19)

Severity: **B** blocker, **M** annoying, **L** minor, **I** idea.

| ID | Area | What happened | What I expected | Sev | Suggestion |
|---|---|---|---|---|---|
| P1 | Dashboard layout | The dashboard's parts (the header with keys, Herdr status and usage; the project list; `Messages:`) are separated only by blank lines, so it's hard to see where one part ends and the next starts. | Each part visibly separated, with a little breathing space. | L | Titled separator lines between the parts, such as `──── Projects ────` and `──── Messages ────`, with one empty line around each. Use the same style for every part of the app (dashboard, inbox, audit, rules, usage). |
| P2 | Dashboard / worktrees | Worktrees made outside SpecForge (plain `git worktree add`) don't appear until each one is registered. The project row says "No features" even though its branches have specs in those worktrees. | Worktrees of a registered project show up under it automatically, or at least are announced. | M | Under a registered project, list its unregistered Git worktrees that hold Spec Kit features, dimmed, with a key to register them (or to register all). Also: the main checkout's line "No features: no feature folders under specs/." is literally true but misleading when its worktrees right below hold features; reword it or hide it when worktrees with features are listed. |
| P3 | Dashboard colours | Project rows and the rows under them (constitution, features, worktrees) look much the same, so projects and features don't separate visually. | You can see at a glance where a project starts and what belongs to it. | L | Different colours (or weight) for project rows and for the feature and worktree rows under them, through the existing named highlight groups. Pairs with P1. Extended (with P6): give each kind of row its own look: project, feature, phase file, workspace, tab, pane/agent. For workspace, tab and pane, follow Herdr's own colours, so the same thing looks the same in both. Keep them named highlight groups with Herdr-like defaults; core stays tool-agnostic. Check in planning whether Herdr's theme colours can be read, or only matched by hand. |
| P4 | Docs / onboarding | There is no quick start. The README lists keys but not the workflow, `?` shows only the colour legend, and the `specs/*/quickstart.md` files are test guides. How projects get registered, when to use `a`, `d`, `n` and `w`, and why a worktree made by hand is invisible all have to be learned by trial. | A short "how you normally use it" path, findable from the README and from inside the dashboard. | M | A "Quick start" section in the README: (1) once per project, `a` (or `d` on a parent folder for many); (2) each new feature, `n` → Start with agent; (3) come back with `w`; (4) a worktree made outside SpecForge needs `a`/`d` (until P2); then the inbox loop (`i`, `t`, `y`, the judge). Maintainer's decision: in-app help goes on the `?` page. The quick start comes first, and further help (keys, then the colour legend) follows below it, so you scroll down only if you need more. |
| P5 | Workspaces / `A` | On an existing feature, `w` opens a workspace with a blank shell tab, then `A` adds a second tab with the agent. `A` on a feature with no workspace refuses ("press w first"). Two steps, plus an unused shell tab. | Start an agent on an existing feature in one step, like `n` → Start with agent does for new ones. | M | `A` without a workspace: open the workspace and start the agent in its first pane. `A` when the first pane is an idle, empty shell: use it instead of a new tab. A second `A` still adds a tab, for a second agent. Background: no earlier decision is reversed. 005 FR-007 covered only features with a workspace; 008 dogfooding only made the refusal message visible. The 008 decision that `A` starts a blank agent (no start line) stays. |
| P6 | Dashboard wording / Herdr terms | The feature's rows show raw Herdr IDs (`Workspace w1H`, `Agent claude (pane w1H:p2)`) and an unexplained `complete`. Nothing says "tab", so `w` then `A` looked like two workspaces when it was one workspace with two tabs. | The rows read in Herdr's visible terms: workspace (sidebar), tab (top bar), pane. | L | Show the agent's tab: `tab 2`, plus its name when you've renamed it (e.g. `tab 2 "stats impl"`). The snapshot pane `label` likely carries it, since 014 reads `label = SpecForge` after `tab rename`; confirm in planning that a manual rename shows up too. Dim or drop the raw IDs. Explain `complete` (worktree + workspace + label), `missing: …` and `[by tag]` on the `?` help page (P4). |
| P7 | Inbox layout and colours (same slice as P1/P3) | In the inbox detail, the parts (status, question band, judge block, keys, recent output) follow each other with no separation, and the judge's lines (verdict, reason, suggested kind, facts) merge with the text around them. | Each part clearly separated, like the dashboard sections in P1. The look the maintainer likes is Herdr's / Claude Code's: an empty line between blocks, a shaded band or frame for the important block. | M | Titled separators (`──── Judge ────`, `──── Agent output ────`) with breathing space, as in P1. Give the judge block its own colour and indent, distinct from SpecForge's text and from the agent's text. Colours to be chosen together ("we will see"). |
| P8 | Key hints consistency (same slice as P1/P3/P7) | The inbox item's key line reads `Keys: t reply · m save as rule · s skip · f open pane`, while the dashboard header and the inbox header use `[t] reply  [m] rule …`. Two styles for the same thing. | One key-hint style everywhere: `[key] action`, the same words for the same action (e.g. `rule` vs `save as rule`, `pane` vs `open pane`). | L | Use the `[key] action` format in every view and line, from one shared helper. Colour the key (the `[x]` part) differently from the action word, so keys stand out. Check all views: dashboard, inbox, audit, rules, usage, reader, vocabulary. |
| P9 | Inbox / question display | In 003 (clarify), the question band highlights the instruction line ("You can reply with a letter…"), while the options table (A, B, C, Short) and the recommendation sit under `Recent output (not stored)` in dim italics. The part you need to decide is the least visible. | The question **and its options** stand out, along with the agent's recommendation. | M | Treat the options and recommendation as part of the question (band or normal weight), not as dim recent output. Or at least don't dim the lines between the question and the end of the agent's turn. |
| P10 | Inbox / judge block | The judge's `reason` line is cut at the window edge ("…This is a spec decision, n…"). 007 stopped question lines from being cut, but the judge lines still are. | The whole reason is readable. | L | Wrap the judge's reason, suggested kind and facts lines like the question lines (hanging indent). |
| P11 | Inbox / judge facts | In 003, which has no tasks.md, the facts say `next task none (tasks.md has no unchecked task)`. In 001, where all 8 tasks are done, they say the same thing. Two different situations get one misleading wording. | The facts tell "no tasks.md yet" apart from "all tasks done". | L | Facts wording: `no tasks.md yet (phase Spec present)` vs `all tasks done (8/8)`; maybe show progress `3/8` when tasks remain. Check that the judge prompt gets the same distinction. |
| P12 | Herdr plugin tabs / judge (UI slice) | One SpecForge tab per project (014), each its own Neovim showing every project; only one of them runs the judge (judge lock), and nothing shows which. | You can see which tab is the judge one. | M | Maintainer's decision (2026-12-19): keep one tab per project. Show the judge holder: in the judge tab's header, e.g. `judge: here (show for sf-playground, auto for sf-pomo)`; in the others, `judge: in the specforge tab`. Settles the 2026-12-16 revisit item "judge lock per project vs one tab for all projects". |
| P13 | Herdr plugin tabs / freshness | The specforge tab, left in the background since the day before, showed project rows `observed 2026-12-18 16:02:53` and agent counts (`3 idle, 3 done`, no `1 working`) that differed from the sf-pomo tab, which was observed 2026-12-19 09:52 at the same moment. A tab doesn't seem to re-read the projects when it's shown again. | A tab shown again shows current data, or clearly marks that its data is old. | M | Re-read projects and the Herdr snapshot when the tab or buffer is shown again (e.g. on `FocusGained`/`BufEnter`, or a light periodic refresh). If not, mark stale data visibly (e.g. `observed 17 h ago` in a warning colour). Check whether `r` fixes it; if the agent counts stay wrong after `r`, it's a bug in the live Herdr subscription of a background Neovim. |
| P14 | Registry across tabs (bug) | `002-weekly-report` was registered (it is in the registry), but the tab showing the inbox still treated its agent as `feature unknown` and counted it in "1 outside registered projects". So no judge ran (no judge line, `read by: claude adapter`), and auto mode for sf-pomo never applied. Cause (code reading): a dashboard re-reads the registry only when it opens (`dashboard.lua:2458`) and after its own actions (`:1923`); `r` (`M.refresh`) doesn't, and other SpecForge Neovims never hear about the change. | Registering a project or worktree in one tab takes effect in every tab, and in the judge's tab. | B | Re-read the registry on `r`, when a tab is shown again (with P13), and when the registry folder changes (fs watcher). Since P12 keeps one Neovim per project, this is a must. Workaround: quit and reopen the SpecForge tabs. |
| P15 | Rules from a feature-unknown item | `m` on an item whose project is unknown offers only `Save to: All projects`, without saying why. The kind was prefilled with the literal question (`T002 is done. Shall I continue with T003?`), so the shared rule S2 matches almost nothing and duplicates S1. It now applies to every project, the real specforge included. The item also shows no judge line at all. | Say why: `project unknown: only the shared list` (or refuse until the project is known). Show `judge: off (project unknown)` on the item. Prefill a general kind, not the literal question. | M | As expected. Also warn when a new rule overlaps an existing one (S2 vs S1). |
| P16 | Rule offer / current item | After saving a rule from a waiting item, that item still waits; the rule only acts on later turns. It felt like it "needs one more trigger". | Saving a rule from an item also answers that item. | L | After saving, ask `Send "<reply>" to this agent now? [Send] [Not now]`, or send it as part of the same confirmation. Confirmed on 2026-12-19 for `m` as well: `m` saved sf-pomo P1 ("yes go continue") while T004's question was waiting. The item stayed at `asks you`, with no re-judge and nothing sent. Also re-run the judge on waiting items when the rules change. |
| P17 | Rules view / starter rule | The maintainer deleted both shared rules, the built-in starter S1 included ("Yes, continue with the next task in tasks.md."). Nothing marks S1 as the starter, and the app can't bring it back: S1 is only created when `rules/shared.json` doesn't exist (`rules.lua:156`). | It's clear that S1 is the base rule, and it can be restored. | L | Mark the starter in the rules view (`S1 (starter)`). Warn before deleting it, or offer disable instead of delete. Add a "restore starter rules" action in `R`. Mention S1 in the `?` help page (P4). UX slice: show built-in rules visibly apart from the developer's own, like a "system prompt" rather than a user addition: their own colour or a dim `built-in` tag, grouped first under a `──── Built-in ────` separator (P1 style), and the same marking wherever the rule is named (inbox judge line, audit). Done on 2026-12-19: the empty `shared.json` was deleted so S1 comes back. |
| P18 | Judge reading the screen | The judge's reason for the T004 question said `"yes go on" is typed in the input box but doesn't look submitted yet`. The input box was empty: that reply had been sent and confirmed (audit 09:22:41), and the judge misread the developer's previous, already sent message on the screen as unsent input. It didn't cause a wrong send (no rule existed then), but such a misreading could block a valid auto reply. | The judge tells already sent messages apart from text pending in the input box. | L | Give the judge the adapter's own reading of the input box (empty or not; the claude preset already detects it, see 008 `start_ready`) as a fact, and tell it to trust that fact over its own reading of the screen. |
| P19 | Audit view colours (UX slice) | Audit rows tell the flow (question → reply · who · outcome), but everything is one colour. | The same colours as the inbox and judge window: the agent's question as in the inbox band, the reply in a reply colour, `auto`/judge in the judge colour, `confirmed` vs `not confirmed`/`refused` in success/warning colours. | L | Reuse the P3/P7 highlight groups in the audit view. Also show the rule used (`S1`, `P1`) on judge rows: the dashboard message says "Judge replied … with S1", but the row doesn't. Mark built-in rules as in P17. |

## Appendix: what was confirmed working

- Auto judge (sf-pomo 002-weekly-report): after T005 the judge replied by itself with S1 ("Yes, continue with the next task in tasks.md."), confirmed; the dashboard showed "Judge replied to claude (002-weekly-report) with S1"; `L` → `A` lists it.
- Show judge (sf-playground): proposals and "asks you" decisions shown with reason, suggested kind and facts.
- Rules saved per project once the project is known (sf-pomo P1); starter S1 restored by deleting the empty shared file.
- Real Claude agents ran `/speckit-implement` (001, pomo 001), `/speckit-clarify` (003), and `n` created 004.

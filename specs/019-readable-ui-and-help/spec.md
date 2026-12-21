# Feature Specification: Readable UI and In-App Help

**Feature Branch**: `019-readable-ui-and-help`

**Created**: 2026-12-21

**Status**: Draft

**Input**: User description: "Readable UI and in-app help (refinement after the 2026-12-19 playground; findings P1, P3, P4, P6, P7, P8, P9, P10, P12, P17, P19).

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
  titled separator lines (for example \"──── Projects ────\", \"──── Messages ────\",
  \"──── Judge ────\", \"──── Agent output ────\"), with one empty line of breathing space around
  each.
- P1 (P9): In the inbox, the agent's question and its options and recommendation stand out
  together. They are not shown as dim \"recent output\".
- P1 (P4): The `?` page starts with a short quick start: (1) once per project, `a`, or `d` on a
  parent folder; (2) each new feature, `n` → Start with agent; (3) come back with `w`, or `A` on
  any feature; (4) answer agents from the inbox (`i`, `t`, `y`), with the judge in show or auto
  mode and reply rules (`m`, `R`). Below it: all keys, then the colour legend, then what
  \"complete\", \"missing: …\", \"[by tag]\" and built-in rules mean. The README gets the same quick
  start.
- P2 (P3): Each kind of row has its own look: project, feature, phase file, workspace, tab,
  pane/agent. Workspace, tab and pane follow Herdr's colours by default, so the same thing looks
  the same in both.
- P2 (P8): One key-hint style everywhere, \"[key] action\", with the same words for the same
  action, drawn by one shared helper. The key part is coloured apart from the action word.
- P2 (P6): Feature rows use Herdr's visible terms: the agent's tab (\"tab 2\", plus its name when
  renamed, for example tab 2 \"stats impl\"), with raw IDs (w1H, w1H:p2) dimmed or dropped.
- P2 (P10, P19): The judge's reason, suggested kind and facts wrap with a hanging indent and are
  never cut. The judge block has its own colour and indent. Audit rows use the same colours as
  the inbox (question, reply, judge/auto, confirmed vs refused) and name the rule used (S1, P1).
- P2 (P12): The judge tab's header says \"judge: here (show for X, auto for Y)\"; the other tabs
  say where the judge runs (\"judge: in the specforge tab\").
- P3 (P17): Built-in rules look like a system default, not a developer addition: their own
  style or a dim \"built-in\" tag, listed first under a \"──── Built-in ────\" separator, and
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

Out of scope: new behaviour (slices A–C); one shared SpecForge tab (rejected)."

**Additions from the maintainer (2026-12-21)**: Slices A–C are now built as 016, 017 and 018: style the lines they added, and write the quick start and key list from today's behaviour, not from the 2026-12-19 text. Also include finding D1 from 016's dogfooding (specs/016-projects-sync-across-tabs/verification.md): a question that only the judge found shows only in the tab that holds the judge lock. It belongs with P12, where the judge's tab shares its decisions with the other tabs.

## Context

The 2026-12-19 playground session showed that SpecForge works but is hard to read. Slices A, B and C of that refinement are built: 016 (projects sync across tabs), 017 (start work on any feature) and 018 (judge and rules correctness). They added lines whose look was left to this slice:

- **016**: the age of data that may be old (`observed 17 h ago`, `last read 3 min ago`, in `SpecForgeStale`) and the "Herdr events were missed" warning.
- **017**: dimmed worktrees not registered yet under their project (`SpecForgeUnregistered`, "slice D picks the style"), the `a` / `D` registration keys, and the one-step `A` confirmation.
- **018**: task-state facts (`no tasks.md yet`, `3/8 done`, all done, no feature folder yet), `judge: off (project unknown)`, `S1 (built-in)` in the rules view with `S` to restore it, the `Send '<reply>' to <agent> now?` step after `m`, and the rule-overlap warning. 018 put "colours and layout of the new lines and marks, including the built-in rule's styling and a `Built-in` separator" and "the `?` help page text about S1" out of its scope, into this slice.

Today's keys, which the quick start and key list describe (not the 2026-12-19 ones):

- **Dashboard**: `j`/`k` move, `Enter` expand or open, `a` add a project (on a dimmed worktree: register it), `D` register all dimmed worktrees of a project, `d` discover projects under a folder, `r` refresh, `x` remove a project, `n` new feature, `w` open the feature's workspace, `A` start an agent (opens the workspace first when there is none), `X` close a workspace, `f` focus an agent's pane, `i` inbox, `L` audit, `R` reply rules, `U` model usage, `v` vocabulary, `?` help, `q` close.
- **Inbox**: `j`/`k` select, `1`–`9` answer a choice, `t` free text or reply, `y` accept the judge's proposal, `m` save a reply rule, `s` skip, `f` open the pane, `L` audit, `q` close.
- **Rules (`R`)**: `j`/`k` move, `e` kind, `r` reply, `c` continues the plan, `t` on/off, `D` delete (on S1: offers to disable), `S` restore the starter rule, `q` close.
- **Audit (`L`)**: `p` next project, `a` all, `A` automatic replies only, `m` save a rule, `q` close.
- **Usage (`U`)**: `r` re-read, `C` clear, `q` close. **Vocabulary**: `j`/`k`, `Enter` open source, `q` close.
- **Reader** (spec and plan view): `K` explain, `gK` explain again, `gs` file brief, `gS` regenerate it.
- The judge's mode (`off`, `show`, `auto`) is set per project in `vim.g.specforge`; it has no key.

One finding from 016's dogfooding is included at the maintainer's request:

- **D1** (behaviour since 014): a turn whose question only the judge found (the adapter did not recognise it) shows only in the tab that holds that project's judge lock. The other tabs have the judge off for that project, so they list no item and count the agent as idle. Seen: the specforge tab showed `Inbox (1)` and `1 waiting, 2 idle`, the bibref tab `3 idle`. It belongs with P12: the judge's tab shares its decisions with the other tabs. This is the one behaviour change in an otherwise look-only slice.

## Clarifications

### Session 2026-12-21

- Q: In the inbox, which lines of an agent's turn get the question's look (the band)? → A: Option A. Every line from the question to the end of the agent's turn gets the band; no detection of options or recommendations (FR-004, FR-005).
- Q: In a tab that does not run the judge, what can the developer do with an item only the judge found? → A: Option A. The same keys as in the judge's tab (`t`, `1`–`9`, `y`, `m`, `s`, `f`); every reply goes through the same checks (FR-025).
- Q: Who checks that someone new to SpecForge can register a project and start an agent using only the `?` page? → A: Option A. Review 1's independent verifier, using only the `?` page, in an isolated Herdr with a synthetic project, reporting every step where it got stuck (SC-008).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Every view is visibly split into parts (Priority: P1)

As a developer, I open the dashboard, inbox, audit, rules or usage view and see at a glance where each part starts and ends: a titled separator line, with one empty line around it.

**Why this priority**: P1 and P7 are the base of the slice: every other change of look sits inside these parts.

**Independent Test**: Open each of the five views on synthetic data; check that each part is introduced by a titled separator line with one empty line around it, in a wide and a narrow window.

**Acceptance Scenarios**:

1. **Given** the dashboard with two projects and inbox messages, **When** it opens, **Then** the header, the project list and the messages are separated by titled lines such as `──── Projects ────` and `──── Messages ────`, each with one empty line around it.
2. **Given** an inbox item with a judge decision and recent agent output, **When** it is shown, **Then** the status, the question, the judge block, the keys and the agent output are separate parts, with `──── Judge ────` and `──── Agent output ────` among the titles.
3. **Given** the audit, rules and usage views, **When** each opens, **Then** its parts use the same separator style.
4. **Given** a window 40 columns wide, **When** any view opens, **Then** separators fit the window width and no title is cut in the middle of a word.

---

### User Story 2 - The decision to make stands out in the inbox (Priority: P1)

As a developer answering an agent, I see the question together with its options and the agent's recommendation, in the question's look, not as dim recent output: every line from the question to the end of the agent's turn has the band.

**Why this priority**: P9: the part needed to decide was the least visible.

**Independent Test**: Show a synthetic clarify-style turn (question, options table A/B/C/Short, recommendation) in the inbox; check that the options and recommendation have the question's look.

**Acceptance Scenarios**:

1. **Given** a clarify-style turn with an instruction line, an options table and a recommendation, **When** the item is shown, **Then** every line from the question to the end of the turn, the options and the recommendation included, is in the question style, and none of them is in the dim agent-output style.
2. **Given** a turn with no options, **When** the item is shown, **Then** only the question lines have the question style, as today.
3. **Given** an explanation line between the options and the recommendation, **When** the item is shown, **Then** it is in the question style too; agent output before the question keeps the agent-output style.

---

### User Story 3 - The `?` page starts with a quick start (Priority: P1)

As a new user, I press `?` on the dashboard and read how SpecForge is normally used, then all keys, then the colour legend, then what the dashboard's words mean.

**Why this priority**: P4: without it, registration and the use of `a`, `d`, `n`, `w` and `A` had to be learned by trial.

**Independent Test**: Press `?`; check the order of sections and that the quick start names today's keys. Review 1's independent verifier registers a project and starts an agent using only that page (SC-008).

**Acceptance Scenarios**:

1. **Given** the dashboard, **When** `?` is pressed, **Then** the page opens at the quick start: (1) once per project, `a` on its folder, or `d` on a parent folder; worktrees made outside SpecForge show dimmed under the project, `a` registers one and `D` all; (2) for each new feature, `n` → Start with agent; (3) to come back, `w`, or `A` on any feature (it opens the workspace first when needed); (4) answer agents in the inbox (`i`, then `t`, `y` or a number), with the judge in `show` or `auto` mode (set in `vim.g.specforge`) and reply rules (`m`, `R`).
2. **Given** the `?` page, **When** the developer scrolls down, **Then** it shows all keys by view, then the colour legend with each sample in its style, then what `complete`, `missing: …`, `[by tag]`, the stale age marker, dimmed worktrees and built-in rules (S1) mean.
3. **Given** the README, **When** it is read, **Then** it has the same quick start, and its key table matches the `?` page.
4. **Given** the `?` page, **When** `q`, `?` or `Esc` is pressed, **Then** it closes, as the legend does today.

---

### User Story 4 - The judge's tab is known, and its decisions reach every tab (Priority: P1)

As a developer with one SpecForge tab per project, I see in each tab's header where the judge runs for each project, and a question that only the judge found shows in every tab.

**Why this priority**: P12 and D1: nothing showed which tab judges, and a judge-found question was invisible in the other tabs, which counted the agent as idle.

**Independent Test**: Two SpecForge tabs, judge on for one project; a turn whose question only the judge finds; check both headers and both inboxes.

**Acceptance Scenarios**:

1. **Given** a tab that holds the judge lock for projects X (show) and Y (auto), **When** its dashboard is shown, **Then** its header says `judge: here (show for X, auto for Y)`.
2. **Given** another tab, **When** its dashboard is shown, **Then** its header says where the judge runs, naming the holding tab in Herdr's visible terms (for example `judge: in the specforge tab`).
3. **Given** the judge is on for some projects in one tab and for others in another, **When** either header is shown, **Then** it says, per project, whether the judge runs here or in which tab.
4. **Given** a turn whose question the adapter did not recognise but the judge did, **When** the judge decides, **Then** within 5 seconds every other SpecForge tab lists the item with the same judge mark, and counts the agent as waiting, not idle.
5. **Given** such a shared item, **When** the developer answers it from a tab that does not hold the judge lock, with `t`, a number or `y` (accept the judge's proposal), **Then** the reply goes through the same checks as any developer reply (006/007) and is recorded in the audit once; `m`, `s` and `f` work as in the judge's tab.
6. **Given** a shared item, **When** it is answered, skipped by the agent's next turn, or the agent's pane ends, **Then** it leaves the inbox of every tab.
7. **Given** the tab holding the judge lock closes, **When** another tab takes the lock, **Then** headers update to the new holder, and items the old holder shared stay listed until their turn ends.

---

### User Story 5 - Each kind of row has its own look, in Herdr's terms (Priority: P2)

As a developer, I tell a project from its features, a phase file, a workspace, a tab and an agent at a glance, and a feature's rows use the words Herdr shows (workspace, tab, pane) rather than raw IDs.

**Why this priority**: P3 and P6: rows looked alike, and `Workspace w1H` / `pane w1H:p2` read like two workspaces when they were two tabs of one.

**Independent Test**: A project with a feature, its phase files, a workspace with two tabs (one renamed by hand) and an agent; check each row's style and the tab wording.

**Acceptance Scenarios**:

1. **Given** an expanded project, **When** the dashboard renders, **Then** project, feature, phase file, workspace, tab and pane/agent rows each use their own named style.
2. **Given** an agent in the second tab of its feature's workspace, **When** the feature's rows render, **Then** they say `tab 2`, and raw IDs such as `w1H` and `w1H:p2` are dimmed or absent.
3. **Given** that tab was renamed in Herdr to "stats impl", **When** the rows render, **Then** they say `tab 2 "stats impl"` (subject to the planning check of FR-016).
4. **Given** the default styles, **When** workspace, tab and pane rows render, **Then** they follow Herdr's colours for those things; **Given** a developer's own colours for the named styles, **Then** those win.
5. **Given** the 016–018 lines (stale ages, dimmed worktrees, `judge: off (project unknown)`, task-state facts, `S1 (built-in)`, the send-now step, the overlap warning), **When** they are shown, **Then** each has a named style chosen in this slice.

---

### User Story 6 - One key-hint style everywhere (Priority: P2)

As a developer, I read every key hint as `[key] action`, with the same words for the same action, and the key coloured apart from the word.

**Why this priority**: P8: two styles (`Keys: t reply · m save as rule` vs `[t] reply  [m] rule`) for one thing.

**Independent Test**: Open each view and an inbox item; check every key-hint line's format and words.

**Acceptance Scenarios**:

1. **Given** an inbox item, **When** its keys are shown, **Then** they read `[t] reply  [m] rule  [s] skip  [f] pane` (same words as the inbox header), not `Keys: t reply · …`.
2. **Given** any view (dashboard, inbox, audit, rules, usage, reader, vocabulary, `?`), **When** its key hints show, **Then** they use `[key] action`, with the `[key]` part in its own style.
3. **Given** the same action in two views (for example saving a rule, opening a pane), **When** both hints show, **Then** they use the same word.

---

### User Story 7 - The judge's words are whole and the audit speaks the inbox's colours (Priority: P2)

As a developer, I read the judge's full reason, suggested kind and facts, in the judge's own colour and indent; and in the audit, I see the same colours as in the inbox and which rule was used.

**Why this priority**: P10 and P19: the reason was cut at the window edge; the audit was one colour and did not name the rule.

**Independent Test**: A judge decision with a 300-character reason in 60- and 40-column windows; an audit with a developer reply, a show-mode decision and an auto reply by S1.

**Acceptance Scenarios**:

1. **Given** a judge reason longer than the window, **When** the item shows, **Then** it wraps with a hanging indent and no character is lost; the same for the suggested kind and the facts.
2. **Given** the judge block, **When** it shows, **Then** it has its own style and indent, distinct from SpecForge's text and the agent's text.
3. **Given** audit rows, **When** the audit opens, **Then** the question is styled as in the inbox, the reply in a reply style, `judge`/`auto` in the judge style, `confirmed` in a success style and `not confirmed`/`refused` in a warning style.
4. **Given** a reply sent by the judge with rule S1 or P1, **When** its audit row shows, **Then** it names the rule (`S1`, `P1`).

---

### User Story 8 - Built-in rules look like a system default (Priority: P3)

As a developer, I see the built-in rule apart from mine, wherever a rule is named.

**Why this priority**: P17's look part; 018 already protects and restores S1.

**Independent Test**: Rules view with S1 and two developer rules; an inbox judge line and an audit row naming S1.

**Acceptance Scenarios**:

1. **Given** the rules view, **When** it opens, **Then** built-in rules are listed first under `──── Built-in ────`, in their own style or with a dim `built-in` tag, then the developer's rules under their own separators.
2. **Given** an inbox judge line or audit row that names S1, **When** it shows, **Then** S1 has the same built-in marking as in the rules view.

---

### Edge Cases

- A window narrower than a separator title: the title is shortened at a word boundary or the line is only the rule; nothing overflows into the next line.
- LazyVim or another setup with `wrap`, `linebreak` or conceal options set globally: separators, bands and hanging indents look the same as with defaults.
- A colourscheme change while a view is open: all new styles are defined again, as 008's are.
- A colourscheme without some linked groups (for example no `DiagnosticOk`): every new style still has a visible default.
- An options table wider than the window: it wraps with the question style kept; no option is cut.
- A turn whose recommendation comes after a long explanation: the explanation is banded too, since everything from the question to the end of the turn is.
- A tab renamed to text that looks like a key hint or contains control characters: it is shown sanitized, as agent text is.
- No tab holds the judge lock for a project whose judge is on (for example the holder just closed): the header says the judge is not running for it, not a stale holder.
- The judge off for every project: headers show no judge part, or `judge: off`.
- A shared judge-found item whose project is not registered in the receiving tab (registry not yet synced): it is shown once the registration arrives, as 016 places agents.
- Two tabs sharing at once, or a decision arriving for a turn already answered: the newest turn wins and an answered item does not come back.
- Agent text that contains `────`, `[x]` or other look-alike text: it is never styled as a separator or key hint (008 FR-010).

## Requirements *(mandatory)*

### Functional Requirements

**Layout and separators (P1, P7)**

- **FR-001**: Every view (dashboard, inbox list and item, audit, rules, usage, `?` page) MUST separate its parts with titled separator lines, with one empty line before and after each.
- **FR-002**: Separator lines MUST be drawn by one shared helper, fit the window width, and stay correct in windows down to 40 columns.
- **FR-003**: The important block of a view (the inbox question, the dashboard's waiting excerpt) MUST have a shaded band or frame, following Herdr's / Claude Code's spacing style.

**Inbox question (P9)**

- **FR-004**: Every line from the question's first line to the end of the agent's turn MUST be shown in the question style, so options and a recommendation after the question are banded with it. The band covers at most `question_lines` (default 40) lines, the last ones of the agent's question message; earlier lines of that message are listed under Agent output, with one line saying how many. SpecForge MUST NOT try to detect options or recommendations in the agent's text.
- **FR-005**: Only agent output before the question MAY keep the agent-output (dim) style.

**Help page and README (P4)**

- **FR-006**: `?` on the dashboard MUST open a help page that starts with the quick start of User Story 3, written from today's keys and behaviour (see Context).
- **FR-007**: Below the quick start, the page MUST list all keys by view, then the colour legend with each sample in its style, then the meaning of `complete`, `missing: …`, `[by tag]`, the stale age marker, dimmed worktrees, `judge: off (project unknown)` and built-in rules (S1, its restore with `S`).
- **FR-008**: The README MUST carry the same quick start, and its key list MUST match the help page.
- **FR-009**: The help page MUST open at its top, scroll, and close with `q`, `?` or `Esc`.

**Row looks and Herdr terms (P3, P6)**

- **FR-010**: Project, feature, phase file, workspace, tab and pane/agent rows MUST each have their own named style.
- **FR-011**: Workspace, tab and pane styles MUST default to Herdr-like colours through a preset; the core MUST NOT require Herdr for these styles to work.
- **FR-012**: A feature's rows MUST name the agent's tab by its position (`tab 2`), plus its name in quotes when it has one other than the default.
- **FR-013**: Raw Herdr IDs (workspace and pane IDs) MUST be dimmed or dropped from feature rows.
- **FR-014**: Every line added by 016, 017 and 018 (stale ages, the missed-events warning, dimmed worktrees, `judge: off (project unknown)`, task-state facts, `S1 (built-in)`, the send-now step, the overlap warning) MUST use a named style chosen in this slice.

**Key hints (P8)**

- **FR-015**: Every key hint in every view MUST use the format `[key] action`, drawn by one shared helper, with the `[key]` part in its own named style, and the same action word for the same action across views.

**Planning checks (constitution VII)**

- **FR-016**: Planning MUST check against the installed Herdr whether its theme colours can be read or only matched by hand, and whether a tab renamed by hand shows in the snapshot's pane `label`. If a manual rename does not show, FR-012 shows the position only.

**Judge block and audit (P10, P19)**

- **FR-017**: The judge's reason, suggested kind and facts MUST wrap with a hanging indent and MUST NOT be cut.
- **FR-018**: The judge block MUST have its own named style and indent, distinct from SpecForge's text and the agent's text.
- **FR-019**: Audit rows MUST reuse the inbox's styles for the question, the reply, the judge or `auto`, and the outcome (`confirmed` in a success style; `not confirmed` and `refused` in a warning style).
- **FR-020**: Audit rows of replies chosen by the judge MUST name the rule used (for example `S1`, `P1`).

**Where the judge runs, and shared judge decisions (P12, D1)**

- **FR-021**: Each SpecForge tab's dashboard header MUST say, for each project with the judge on, whether its judge runs here (with the mode) or in which tab, naming that tab in Herdr's visible terms. The form for a holder is `judge: here (show for X, auto for Y)`; for others, `judge: in the <name> tab`.
- **FR-022**: The header MUST update within 5 seconds when the judge lock moves to another tab or is released.
- **FR-023**: When the judge finds a question in a turn the adapter did not recognise, the tab holding the judge lock MUST share the item and its judge decision so that every other SpecForge tab lists it with the same mark and counts the agent as waiting, within 5 seconds.
- **FR-024**: A shared item MUST leave every tab's inbox when it is answered, when the agent starts a new turn, or when its pane ends.
- **FR-025**: A shared item MUST offer the same keys in every tab as in the judge's tab (`t`, `1`–`9`, `y`, `m`, `s`, `f`). A reply to it from any tab, `y` included, is the developer's reply and MUST go through the same checks as any developer reply (006/007: state, completion, screen check, audit record before sending). Only the tab holding the judge lock MUST send automatic replies; other tabs MUST NOT judge that project or send automatic replies for it.
- **FR-026**: Shared decisions MUST stay in SpecForge's local state; agent text in them MUST be masked and sanitized as in the inbox, and MUST NOT be written anywhere it is not today (constitution V).

**Built-in rules (P17)**

- **FR-027**: The rules view MUST list built-in rules first under a `──── Built-in ────` separator, in their own style or with a dim `built-in` tag, then the developer's rules.
- **FR-028**: Wherever a rule is named (rules view, inbox judge line, audit, dashboard "Judge replied" message), a built-in rule MUST carry the same marking.

**Configurability and safety of the look**

- **FR-029**: Every new style MUST be a named highlight group defined with a default that a developer or colourscheme can override, and MUST be defined again on every colourscheme change, as 008's are.
- **FR-030**: Styles and separators MUST be placed only from SpecForge's own layout, never from what agent text contains (008 FR-010).
- **FR-031**: Nothing that 007 or 008 made whole (question lines, choices, the waiting excerpt) MUST be cut or hidden by this slice.
- **FR-032**: Existing suites MUST keep passing; render tests that compare output MUST be updated, not deleted.

### Key Entities

- **Separator**: a titled line between parts of a view, with its title and width; drawn by one helper.
- **Key hint**: a key and its action word, drawn as `[key] action` by one helper.
- **Named style**: a highlight group with a default (possibly a Herdr-like preset) that the developer may override; one per kind of row, block and mark.
- **Help page**: the quick start, keys by view, colour legend and glossary, shown by `?`.
- **Judge holder**: for each project with the judge on, the tab that holds its judge lock, named in Herdr's visible terms.
- **Shared judge decision**: an item the judge found, with its mark, its project, feature and pane, and the turn it belongs to; visible to every SpecForge tab while the turn waits.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In each of the 6 views (dashboard, inbox, audit, rules, usage, `?` page), every part is introduced by a titled separator with one empty line around it, at 120 and 40 columns.
- **SC-002**: No key hint in any view uses a format other than `[key] action`, and no action has two different words across views (checked over every view's rendered text).
- **SC-003**: For the playground's 003 clarify turn (question, options A/B/C/Short, recommendation), 100% of the option and recommendation lines have the question style and none has the agent-output style.
- **SC-004**: A judge reason, suggested kind and facts of 300 characters each are shown with no character lost at 60 and 40 columns.
- **SC-005**: Every audit row of a judge reply names its rule, in 10 of 10 synthetic rows.
- **SC-006**: With two tabs, both headers say where each project's judge runs, and update within 5 seconds after the holder closes, in 10 of 10 tries.
- **SC-007**: A turn whose question only the judge found appears in the non-holding tab, with the same mark and the agent counted as waiting, within 5 seconds, in 10 of 10 tries; after it is answered from either tab, it is gone from both within 5 seconds and the reply is recorded once.
- **SC-008**: Opening `?` shows the quick start in the first screen. Review 1's independent verifier, using only that page, in an isolated Herdr with a synthetic project, registers the project and starts an agent on a feature in one try, and reports every step where it got stuck; a step where it got stuck is a finding.
- **SC-009**: Every row kind (project, feature, phase file, workspace, tab, pane/agent) and every line from 016–018 listed in FR-014 has its own named style, each overridable, as shown in the legend.
- **SC-010**: All existing offline and live suites pass.
- **SC-011**: In dogfooding, the maintainer judges that the parts of each view are told apart at a glance, and accepts the colours.

## Assumptions

- The first-screen layout, the exact separator titles and the colours are chosen with the maintainer during dogfooding; the spec fixes the structure, not the colours.
- "Herdr's visible terms" for the judge's tab: the name of the Herdr workspace that holds the SpecForge tab (for example `the specforge tab`), since there is one SpecForge tab per workspace's project.
- The help page replaces today's legend-only float on `?`; the legend becomes one of its sections.
- The judge's mode has no key; the quick start says it is set in `vim.g.specforge`, with a pointer to the configuration example.
- The quick start's step for worktrees made outside SpecForge reflects 017 (dimmed rows, `a` / `D`), replacing the 2026-12-19 note "until P2".
- D1 is the only behaviour change. Shared judge decisions add no new judge, rule or send path; they only make the holder's existing decisions visible elsewhere.
- How shared decisions travel between tabs (for example through SpecForge's state folder, as 016's registry sync does) is a planning decision.
- Herdr-like default colours are a preset; when Herdr's theme cannot be read (FR-016), they are matched by hand to Herdr's default theme.
- Best-effort components (constitution VI), with their expected limitations stated here so the reviews judge against them:
  - **Tab names from Herdr**: a manual rename may not reach SpecForge (FR-016); then the position alone is shown.
- Tests use isolated registry, rules and state folders, synthetic projects and an isolated Herdr, as in earlier slices.
- *(Added at planning, research R3.)* A tab's name is on Herdr's tab (`tabs[].label` in the snapshot), not on the pane's `label`; an unrenamed tab's label is its number. Confirmed on Herdr 0.9.5 with `tab rename`; a rename in the TUI is checked in dogfooding.
- *(Added at planning, research R5.)* "The question's first line" is the first line of the agent's question message, as the adapter reports it (`claude`: the last message, from its marker to the input box). With no detection (clarification 1), the message's start is the nearest boundary the adapter knows. A message longer than 40 lines is banded from its last 40, with a line saying how many earlier lines are under Agent output. Adapters that report no message band the question as today.
- *(Added at planning, research R4.)* Raw Herdr IDs are dropped from rows, not dimmed.
- *(Added at planning, research R10.)* `s` on a shared item skips it in that tab only; skipping sends and records nothing, as today.

## Out of Scope

- New behaviour other than D1 (slices A–C are built as 016–018).
- One shared SpecForge tab for all projects (rejected).
- A key to switch the judge's mode.
- D2 and D3 (done in 018).
- Reading or changing Herdr's own theme or configuration.

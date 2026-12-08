# Feature Specification: UX Improvements

**Feature Branch**: `008-ux-improvements`

**Created**: 2026-12-07

**Status**: Draft

**Input**: User description: "UX Improvements: a small design and convenience pass over the dashboard and inbox, from findings deferred while dogfooding 005–007. (1) Dashboard colours (F1) … (2) Inbox question highlight (T5) … (3) Hand the next step to the new agent (F3) … (4) Grouping clarity (F2) … Out of scope: new agent behaviour, judge or rule changes, Evidence Hooks. This spec also updates VISION.md: 008 becomes UX Improvements, and Evidence Hooks & Completion Gate moves to 009."

This slice collects four findings that the maintainer approved as limitations while dogfooding 005, 006 and 007, and deferred to one UX pass:

- **F1 (005)**: the dashboard is one colour. Agent states, features that have agents, and artifact rows all look the same.
- **T5 (006, then more strongly in 007)**: in the inbox detail view, the agent's question looks the same as SpecForge's own headings, judge lines and keys. The developer loses track of where the question starts and ends and what it asks.
- **F3 (005)**: after "Start with agent", the `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> ` line is only copied to a Neovim register. The developer must focus the agent and paste it. The line itself is needed because Spec Kit numbers a new spec only from its own checkout's `specs/` folder, so parallel features would clash without it.
- **F2 (005)**: Herdr's sidebar groups agents by Herdr workspace, while SpecForge groups them by project and feature, so the two views are hard to match.

This slice changes how things look and removes one manual step. It adds no new agent behaviour and changes no judge, rule, inbox or audit logic.

## Clarifications

### Session 2026-12-07

- Q: How should the agent's question stand out in the inbox, compared with the rest of the agent's text? → A: Option B. The question sits on a subtle background band (the default links to the editor's visual-selection or cursor-line style) and is bold. Other agent text uses a softer colour, and SpecForge's text stays normal (FR-007).
- Q: How should SpecForge show which Herdr sidebar group (Herdr workspace) each agent belongs to? → A: Option B. The Herdr workspace name appears, dimmed, on the agent row, and only when it differs from the agent's feature name. When the names match, nothing is added (FR-016).
- Q: Which default colours should the agent states use on the dashboard? → A: Option A, diagnostic colours: blocked = error, waiting = warning, working = info, starting = hint, idle and done = ok, unknown and ended = comment (FR-004).
- Q: After the start line is typed into the new agent, should SpecForge also move you to that agent's pane? → A: Option B. Focus stays in the dashboard, with the cursor on the new agent's row (the feature row if the agent is not listed yet). The message says the line is waiting and that `f` opens the agent. SpecForge never jumps to the pane by itself (FR-013). *Planning note (research R6): 005 already focuses the new Herdr workspace, so "stays in the dashboard" applies to the Neovim cursor only.*
- Q: Should the start line also be typed when you add an agent later to a feature that already exists (dashboard key `A`)? → A: Option A, no. `n` with "Start with agent" is the full guided start and types the line. `A` starts a plain agent, for investigation or any other work, with nothing typed and nothing copied, as today (FR-013).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Read the agent's question at a glance (Priority: P1)

The developer opens an inbox item. The agent's own text (its question, its choices and its recent output) is shown in a style clearly different from SpecForge's text (headings, labels, judge and decision lines, key hints). The question itself stands out the most, so the developer sees at once where it starts and ends and what it asks.

**Why this priority**: The maintainer raised it twice, the second time as the main obstacle to answering quickly. Answering is the inbox's core job, and misreading a question can lead to a wrong reply.

**Independent Test**: With a scripted fake Herdr session, open a blocked item with choices and a waiting item with judge lines. Check that every line of agent text carries an agent-text style, that the question lines carry the question style, and that no SpecForge heading, judge line or key hint carries either style.

**Acceptance Scenarios**:

1. **Given** an open inbox item, **When** it is shown, **Then** the question lines use the question style, the choices and recent output use the agent-text style, and SpecForge's headings, labels, judge/decision lines and key hints use neither.
2. **Given** a question that wraps over several lines, **When** it is shown, **Then** every wrapped line uses the question style, and the line after the question does not.
3. **Given** the dashboard's Inbox section, **When** items are listed, **Then** the question excerpt on each line uses the question style and the rest of the line does not. The inbox view's own list shows no excerpt; only its `!` or `?` mark is styled.
4. **Given** agent text that contains control characters or text that looks like SpecForge's own markers, **When** it is shown, **Then** it is sanitized as before and still styled as agent text. It never changes styles or the layout of SpecForge's own lines.

---

### User Story 2 - Hand the next step to the new agent (Priority: P1)

The developer starts a feature with "Start with agent". When the new agent is ready, SpecForge types the feature's start line into the agent's input (for the `claude` preset, `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> `) without submitting it. The developer focuses the agent and types only the description.

**Why this priority**: This happens at the start of every feature, and the manual paste was the one remaining step in "start a feature". It is independent of the visual changes.

**Independent Test**: In the fake Herdr session, start a feature with an agent whose preset has a start-line template. Check that the agent's pane received exactly the filled-in line with no submit, and that the message says so. Repeat with a preset that has no template, and with a send that fails. Check that in both cases nothing (or nothing more) is sent, the line is copied to the register, and the message says it was copied.

**Acceptance Scenarios**:

1. **Given** an agent preset with a start-line template, **When** "Start with agent" succeeds, **Then** SpecForge types the filled-in line into that agent's input once and does not submit it. SpecForge adds no focus change beyond 005's workspace focus. In the dashboard, the cursor goes to the new agent's row (or the feature row if the agent is not listed yet). The message says the line is waiting in the agent's input and that `f` opens the agent.
2. **Given** an agent preset with no start-line template, or a feature started without an agent, **When** the start succeeds, **Then** the behaviour is today's: the line is copied to the register and the message says "Next step copied".
3. **Given** the line could not be delivered (the agent was not ready in time, the send was refused, or Herdr went away), **When** the start finishes, **Then** the line is copied to the register, the message says it was not typed into the agent and was copied instead, and SpecForge never retries the send by itself.
4. **Given** a developer-configured template, **When** a feature starts, **Then** the developer's template is used instead of the preset's default. An empty template turns typing off for that preset.

---

### User Story 3 - See agent states and active features in colour (Priority: P2)

On the dashboard, each agent state has its own colour, features with at least one agent are highlighted, and artifact rows are dimmed. The state words stay, so the dashboard still reads correctly without colour.

**Why this priority**: It speeds up scanning a busy dashboard. Nothing is lost without it, since the words are already there.

**Independent Test**: Render the dashboard from a fixed snapshot with one agent in each state, a feature with an agent, a feature without one, and artifact rows. Check the style on each row. Then override one style and check that the override is used.

**Acceptance Scenarios**:

1. **Given** agents in each state (blocked, waiting, working, idle, done, starting, unknown, ended), **When** the dashboard is shown, **Then** each agent's state word uses its state's style, and the 007 waiting mark (`?`) in the Inbox section uses the waiting style. With the defaults (FR-004), blocked is error-coloured, waiting warning-coloured, and unknown and ended comment-grey.
2. **Given** a feature with at least one agent and one with none, **When** the dashboard is shown, **Then** the first feature's row uses the "feature with agents" style and the second does not.
3. **Given** artifact rows, **When** the dashboard is shown, **Then** they use a dimmed style, and the row under the cursor stays readable.
4. **Given** a colourscheme or the developer defines one of SpecForge's named styles, **When** the dashboard or inbox is shown, **Then** that definition is used, and changing the colourscheme does not remove SpecForge's defaults.

---

### User Story 4 - Match SpecForge's view with Herdr's (Priority: P3)

The developer sees in Herdr's sidebar that agents are grouped by Herdr workspace. In SpecForge, an agent row shows the Herdr workspace name when it differs from the agent's feature name, so the developer can see where the two views disagree.

**Why this priority**: It only matters when the two views disagree, which the one feature = one workspace layout from 005 makes rare.

**Independent Test**: From a fixed snapshot where a feature's agent runs in its own labelled workspace, and another agent runs in a workspace that holds several features, check that only the second agent's row names its Herdr workspace.

**Acceptance Scenarios**:

1. **Given** an agent in a Herdr workspace whose name differs from the agent's feature name, **When** the dashboard lists it, **Then** its row shows the workspace name as Herdr's sidebar shows it, in a dimmed style.
2. **Given** an agent whose workspace name equals its feature name, **When** the dashboard lists it, **Then** no workspace name is added to its row.
3. **Given** a workspace name that contains control characters or is very long, **When** it is shown, **Then** it is sanitized and shortened like other agent-provided text.

---

### Edge Cases

- A colourscheme is loaded or changed while the dashboard or inbox is open: SpecForge's default styles are restored without overriding the developer's own definitions.
- A terminal without true colour or with a monochrome theme: every state and role still has its word or marker, so nothing depends on colour alone.
- The agent is ready but the developer has already focused its pane and started typing before the start line arrives: SpecForge never clears or submits the developer's input. When the preset can see the input box is not empty (the `claude` preset can), nothing is typed, the line is copied, and the message says why. A preset without that check types the line after the developer's text, and the message says it was typed.
- The developer starts two features with agents at once: each line goes only to the agent started for that feature.
- The developer adds an agent to an existing feature with `A`: the agent starts plain. Nothing is typed and nothing is copied, as today.
- An inbox question longer than the screen: the question style covers all of it, and the existing bounds on shown text still apply.
- Herdr is offline: there are no agent states, no workspace names and no start-line sending. Colours for artifact and feature rows still apply.

## Requirements *(mandatory)*

### Functional Requirements

**Styles (shared by F1, T5, F2)**

- **FR-001**: Every colour or emphasis SpecForge uses MUST come from a named style. The style names MUST be documented. Each default MUST be a link to a standard editor style, so it follows the developer's colourscheme.
- **FR-002**: A definition by the developer or the colourscheme MUST win over SpecForge's default. Changing the colourscheme MUST NOT leave a SpecForge style undefined.
- **FR-003**: Style MUST NOT be the only carrier of meaning. Every state, role and marker already shown as text MUST still be shown as text.

**Dashboard colours (F1)**

- **FR-004**: Each agent state MUST have its own style, and the 007 "waiting for a reply" marking MUST have one too. By default these link to the editor's diagnostic styles as follows: blocked to error, waiting to warning, working to info, starting to hint, idle and done to ok, and unknown and ended to comment.
- **FR-005**: A feature row with at least one live agent MUST use the "feature with agents" style. Other feature rows MUST NOT use it.
- **FR-006**: Artifact rows (the files listed under a feature) MUST use a dimmed style. Project, feature and agent rows MUST NOT be dimmed.

**Inbox question highlight (T5)**

- **FR-007**: In the inbox detail view, the lines holding the agent's question MUST use the question style: a subtle background band across the whole line, plus bold. By default the band links to the editor's visual-selection or cursor-line style. Every other line of agent-provided text (choices, recent output, context) MUST use the agent-text style, which is a softer colour with no background.
- **FR-008**: SpecForge's own lines in the inbox (headings, labels, judge and decision lines, notices, key hints) MUST use neither the question style nor the agent-text style.
- **FR-009**: In the dashboard's Inbox section, the question excerpt MUST use the question style. The inbox view's list shows no excerpt, so only its `!` or `?` mark is styled (FR-004).
- **FR-010**: Styling MUST apply after sanitizing and MUST depend only on where SpecForge placed the text, never on what the agent text contains.

**Hand the next step to the new agent (F3)**

- **FR-011**: Each agent preset MAY define a start-line template with a placeholder for the feature name. The `claude` preset MUST ship the template `/speckit-specify SPECIFY_FEATURE_DIRECTORY=specs/<name> `. The core MUST NOT assume any particular agent, command syntax or vendor.
- **FR-012**: The developer MUST be able to set the template per preset or per project in their own configuration. An empty template MUST turn typing off.
- **FR-013**: Only after a successful `n` → "Start with agent" whose preset has a template, SpecForge MUST send the filled-in line to that agent's input exactly once, without submitting it, and MUST send nothing to any other pane. SpecForge MUST NOT change focus beyond 005's existing focus of the new Herdr workspace. It MUST NOT focus the agent's pane by itself. In the dashboard, the cursor MUST go to the new agent's row, or to the feature row if the agent is not listed yet. The message MUST name the key that opens the agent. *(Corrected at planning, research R6: 005 FR-003 already focuses the new workspace, so Herdr shows the new workspace after `n`.)*
- **FR-014**: If there is no template, no agent, or the line was not delivered, SpecForge MUST copy the line to the register as today. Its message MUST say whether the line was typed into the agent or copied, and why it was copied. SpecForge MUST NOT retry a failed send by itself.
- **FR-015**: Sending the start line MUST use the same action guard as other Herdr actions (one action at a time) and MUST be recorded in the existing workspace action log.

**Grouping clarity (F2)**

- **FR-016**: An agent row MUST show the name of the Herdr workspace that holds the agent, sanitized and shortened, in a dimmed style, when that name differs from the agent's feature name. If the names match, or the feature is unknown and the workspace has no name, nothing is added.

**Scope and documents**

- **FR-017**: This slice MUST NOT change which agents or items are listed, what is sent to agents (other than FR-013), judge or rule decisions, or the audit trail.
- **FR-018**: VISION.md MUST list 008 as UX Improvements and move "Evidence Hooks & Completion Gate" to a later slice. (Written as 009; after main's 009 Explain Highlighted Text was merged in, Evidence Hooks is 010.)

### Key Entities

- **Named style**: a name SpecForge uses for one role (an agent state, a feature with agents, a dimmed row, agent text, a question, a workspace name), with a default that links to a standard editor style.
- **Start-line template**: per agent preset, optionally overridden by the developer per preset or project. A one-line text with a feature-name placeholder, typed into a new agent's input without submitting it.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In dogfooding, the maintainer can say what an inbox item's question is, and where it ends, without reading the surrounding lines. The maintainer confirms that the T5 complaint is resolved.
- **SC-002**: Starting a feature with an agent and reaching a running `/speckit-specify` takes no paste step. The developer presses one key to open the agent, types only the description and presses Enter.
- **SC-003**: In 100% of tested cases where the start line could not be typed, the line is in the register and the message says so.
- **SC-004**: On a dashboard with agents in at least four different states, the maintainer finds the blocked and waiting agents at a glance. The dashboard stays fully readable with colours turned off.
- **SC-005**: For every agent on the dashboard, the developer can name the Herdr sidebar group it belongs to without opening Herdr.
- **SC-006**: All existing offline suites and live checks still pass, and their listed items and sent text are unchanged apart from FR-013.

## Assumptions

- For FR-016, names are compared exactly as Herdr reports them, after sanitizing. Comparing names only shows where the views differ: it does not change the grouping.
- The start line is typed through Herdr's input-sending action (the same one 006 uses for answers), after the agent reports ready, within the existing start sequence and its timeouts.
- Templates live in the developer's Neovim configuration next to the existing agent preset settings, never in the repository.
- The shipped `claude` template keeps the trailing space, so the developer's description follows directly.
- Tests stay lean (constitution, maintainer preference): one style check per role, one F3 test per outcome (typed, no template, failed), and the existing suites. Dogfooding is done together with the maintainer.

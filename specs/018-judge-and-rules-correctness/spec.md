# Feature Specification: Judge and Rules Correctness

**Feature Branch**: `018-judge-and-rules-correctness`

**Created**: 2026-12-20

**Status**: Draft

**Input**: User description: "Judge and rules correctness (refinement after the 2026-12-19 playground; findings P11, P15, P16, P17, P18).

Context: in the playground session the auto judge worked end to end (S1 answered \"T005 is done.
Shall I continue with T006?\" by itself, confirmed). But the session showed five gaps in what the
judge is told and in how rules are made:
- The facts said \"next task none (tasks.md has no unchecked task)\" both for a feature with no
  tasks.md and for one with all tasks done (P11).
- `m` on an item whose project was unknown offered only \"All projects\", silently. It prefilled
  the rule kind with the literal question, so the shared rule matched almost nothing and
  duplicated S1. The item showed no judge line at all (P15).
- After a rule was saved from a waiting item (with `m` or the offer after `t`), the item kept
  waiting: no re-judge, nothing sent (P16).
- The maintainer deleted the starter rule S1 without noticing it was the built-in one, and the
  app had no way to bring it back. S1 is created only when the shared rules file does not
  exist (P17).
- The judge's reason claimed \"'yes go on' is typed in the input box but doesn't look
  submitted\". The box was empty: the judge mistook the developer's previous, already sent
  message for pending input (P18).

User stories:
- P1: The judge's facts and the inbox tell \"no tasks.md yet\" from \"all tasks done (8/8)\", and
  show progress (\"3/8\") when tasks remain.
- P1: Saving a rule from a waiting item also deals with that item: after saving, I'm asked
  \"Send '<reply>' to this agent now? [Send] [Not now]\". When rules change, the judge looks again
  at items still waiting.
- P1: An item whose project is unknown says so (\"judge: off (project unknown)\"). `m` on it
  explains why only the shared list is offered, or refuses until the project is known.
- P2: The starter rule is marked as built-in. Deleting it asks first and offers to disable it
  instead. A \"restore starter rules\" action brings it back.
- P2: The rule kind is prefilled with a general description (the judge's suggested kind), never
  the literal question. Saving warns when the new rule overlaps an existing one (for example
  S2 vs S1).
- P2: The judge is given the adapter's own reading of the input box (empty or not; the claude
  preset already detects it, see 008 `start_ready`) as a fact, and trusts it over its own
  reading of the screen.

Requirements:
- Facts distinguish: no tasks.md; tasks.md with N of M done and a next task; all done. The judge
  prompt gets the same distinction.
- The \"send now\" step after saving goes through the same confirmation and delivery checks as a
  developer reply (006/007: state, completion seq, screen check, audit record before sending).
  It is recorded as authorized by the developer.
- Re-judging after a rule change runs only on items still waiting, once per change, and keeps
  the 5-in-a-row limit and every 007 safety check.
- Restore re-adds S1 with its original kind and reply. It never overwrites the developer's
  rules.
- Agent-agnostic: the input-box fact comes from the adapter; adapters that can't tell report
  \"unknown\".

Acceptance:
- 003-like (no tasks.md) and 001-like (8/8 done) items show different facts, and the judge
  prompt differs to match.
- Save a project rule with `m` on a waiting item, choose Send: it is delivered once, and the
  audit shows it. Choose Not now: nothing is sent, and the next matching turn uses the rule.
- An unknown-project item shows \"judge: off (project unknown)\", and `m` explains the shared-only
  choice.
- Delete S1: it asks first and offers disable. Restore brings S1 back.
- With the input box empty and an earlier reply visible on screen, the judge does not report
  pending input.

Out of scope: colours and layout of these lines (slice D); new judge back ends.

Also included, from 016's dogfooding (specs/016-projects-sync-across-tabs/verification.md): D2, the judge's facts wording for a feature that has no folder yet, and D3, a removed worktree's inbox item keeps its old judge mark."

## Context

In the 2026-12-19 playground session the auto judge worked end to end: S1 answered "T005 is done. Shall I continue with T006?" by itself, and the answer was confirmed. The session also showed gaps in what the judge is told and in how rules are made:

- **P11**: the facts said "next task none (tasks.md has no unchecked task)" both for a feature with no `tasks.md` and for one with every task done.
- **P15**: `m` on an item whose project was unknown offered only "All projects", without saying why. It prefilled the rule kind with the literal question, so the new shared rule matched almost nothing and duplicated S1. The item showed no judge line at all.
- **P16**: after a rule was saved from a waiting item (with `m`, or the offer after `t`), the item kept waiting: no re-judge, nothing sent.
- **P17**: the maintainer deleted the starter rule S1 without noticing it was the built-in one, and the app could not bring it back. S1 is created only when the shared rules file does not exist.
- **P18**: the judge's reason claimed "'yes go on' is typed in the input box but doesn't look submitted". The box was empty: the judge mistook the developer's previous, already sent message for pending input.

Two findings from 016's dogfooding (specs/016-projects-sync-across-tabs/verification.md) belong to the same area and are included:

- **D2**: for a feature with no `specs/<id>/` folder yet ("not specified yet"), the facts say "could not be read (Feature folder cannot be read: broken link or vanished path)". The missing folder is expected at that stage; the wording suggests something is broken.
- **D3**: after a worktree is removed, its waiting item stays in the inbox as an agent outside registered projects (`feature unknown`), but keeps its earlier judge mark (`→ would ask`) from when it was placed. No new turn of it is judged (016 FR-004 holds); only the mark is stale.

This slice makes the facts and judge marks truthful, makes a saved rule deal with the item it came from, protects and restores the starter rule, and gives the judge the adapter's reading of the input box.

## Clarifications

### Session 2026-12-20

- Q: After a rule is saved from a waiting item and the developer chooses Not now, does the re-judge after the rule change skip that item? → A: Option A. It skips that item for its current turn; the rule applies from the agent's next turn. Other waiting items are re-judged as usual (FR-008, FR-009).
- Q: How is a rule overlap detected? → A: Option A, local wording comparison with no model call: warn when the new kind shares most of its meaningful words with an enabled rule's kind, or the replies are identical. The warning MUST show the full kind and reply of both rules, so the developer can see a difference in meaning that shared words hide (for example "Should I run the tests?" vs "Should I not run the tests?") (FR-022).
- Q: What does the kind field start with on `m` when the judge has made no suggestion for the item? → A: Option B. If an AI judge is configured, `m` asks it for a kind and shows "suggesting…"; with no AI judge, or when the call fails or times out, the field is empty with a short example hint (FR-020, FR-021).
- Q: Which waiting items are re-judged after a rule change? → A: Option A. Only those the changed list applies to: a shared-list change re-judges every waiting item with the judge on; a project-list change re-judges only that project's waiting items (FR-009).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Facts tell the task state apart (Priority: P1)

The judge's facts and the inbox details say which of these holds for the item's feature: no feature folder yet, no `tasks.md` yet, `tasks.md` with N of M done and a next task, or every task done (M of M). The judge's prompt gets the same distinction.

**Why this priority**: The judge decides whether "continue with the next task" is a safe reply from these facts. Treating "no tasks yet" like "all done", or a normal early state like an error, gives it and the developer a wrong picture.

**Independent Test**: Make four synthetic features: one with no feature folder, one with a folder but no `tasks.md`, one with 3 of 8 tasks done, one with 8 of 8 done. Put a waiting item on each and compare the facts lines and the judge prompts.

**Acceptance Scenarios**:

1. **Given** a waiting item whose feature has a folder but no `tasks.md` (like 003), **When** its details are shown, **Then** the facts say there is no `tasks.md` yet, and the judge prompt says the same.
2. **Given** a waiting item whose feature has 8 of 8 tasks done (like 001), **When** its details are shown, **Then** the facts say all tasks are done (8/8), and the judge prompt says the same, differently from scenario 1.
3. **Given** a feature with 3 of 8 tasks done, **When** its details are shown, **Then** the facts show the progress (3/8) and the next task.
4. **Given** a feature whose folder does not exist yet (not specified yet), **When** its details are shown, **Then** the facts say there is no feature folder yet, not that something could not be read.
5. **Given** a feature folder that exists but cannot be read (for example a broken link), **When** its details are shown, **Then** the facts still say it could not be read, with the reason.

---

### User Story 2 - A saved rule deals with the item it came from (Priority: P1)

After the developer saves a rule from a waiting item (with `m`, or with the offer after `t`), SpecForge asks "Send '<reply>' to this agent now? [Send] [Not now]". Send delivers the rule's reply to that agent through the same checks as a developer reply. When the rules change, the judge looks again at items still waiting.

**Why this priority**: This is finding P16. Today the developer saves a rule for the very question in front of them, and that question still waits; it feels broken.

**Independent Test**: With a waiting item, press `m`, save a project rule, and choose Send: the reply is delivered once and the audit shows it as authorized by the developer. Repeat and choose Not now: nothing is sent, and the next matching turn uses the rule.

**Acceptance Scenarios**:

1. **Given** a waiting item, **When** the developer saves a rule from it with `m` and chooses Send, **Then** the rule's reply is delivered to that agent exactly once, after the same confirmation and delivery checks as a developer reply, and the audit records it as authorized by the developer.
2. **Given** the same, **When** the developer chooses Not now, **Then** nothing is sent to the agent, the item keeps waiting and is not judged again in its current turn, and the agent's next matching turn is judged with the new rule.
3. **Given** a waiting item, **When** the developer saves a rule through the offer after `t`, **Then** the same "Send now?" step follows only if the item is still waiting; if the `t` reply already answered it, no second reply is offered or sent.
4. **Given** the item changed state between saving and Send (the agent moved on, a new turn started, the screen no longer matches), **When** the developer chooses Send, **Then** nothing is sent and SpecForge says why, as for a developer reply.
5. **Given** two items are waiting, **When** a rule is added, edited, enabled, disabled, deleted or restored, **Then** the judge looks again once at each item still waiting that the changed list applies to (every item for the shared list; only that project's items for a project list), and every auto reply that results keeps the 5-in-a-row limit and every 007 safety check.

---

### User Story 3 - An item with an unknown project says so (Priority: P1)

An item whose project is unknown shows "judge: off (project unknown)". `m` on it says why only the shared list is offered.

**Why this priority**: This is finding P15. A rule saved from such an item silently went to every project, the developer's real ones included.

**Independent Test**: Make a waiting item for an agent outside every registered project. Check its judge line, then press `m` and read the explanation before saving.

**Acceptance Scenarios**:

1. **Given** a waiting item whose project is unknown, **When** it is shown in the inbox, **Then** its judge line reads "judge: off (project unknown)".
2. **Given** the same item, **When** the developer presses `m`, **Then** before choosing where to save, SpecForge says that the project is unknown and so only the shared list (all projects) is offered.
3. **Given** a waiting item that had a judge mark, **When** its worktree is removed and the item becomes an agent outside registered projects (D3), **Then** the earlier judge mark is dropped and the item shows "judge: off (project unknown)".

---

### User Story 4 - The starter rule is protected and can be restored (Priority: P2)

The starter rule S1 is marked as built-in. Deleting it asks first and offers to disable it instead. A "restore starter rules" action brings it back.

**Why this priority**: This is finding P17. Losing S1 silently turns off the most useful automatic reply, and today only deleting the rules file brings it back.

**Independent Test**: In the rules view, delete S1: a question appears that offers disable. Delete it anyway, then use "restore starter rules": S1 is back with its original kind and reply, and the developer's own rules are unchanged.

**Acceptance Scenarios**:

1. **Given** the rules view, **When** it lists the shared rules, **Then** S1 is marked as built-in.
2. **Given** S1 exists, **When** the developer deletes it, **Then** SpecForge asks first and offers Disable as an alternative; choosing Disable keeps S1, disabled.
3. **Given** S1 was deleted, **When** the developer uses "restore starter rules", **Then** S1 is back with its original kind and reply, enabled, and no other rule is changed.
4. **Given** S1 exists (enabled, disabled or edited by the developer), **When** the developer uses "restore starter rules", **Then** S1 is not overwritten and SpecForge says it is already present.

---

### User Story 5 - A general kind and an overlap warning (Priority: P2)

When a rule is made from an item, the kind is prefilled with a general description (the judge's suggested kind), never the literal question. Saving warns when the new rule overlaps an existing one (for example S2 vs S1).

**Why this priority**: A rule whose kind is the literal question matches almost nothing, and a duplicate of S1 makes the rules harder to read and to trust.

**Independent Test**: Press `m` on an item whose question is "T002 is done. Shall I continue with T003?": the kind field holds a general description, not that text. Save a rule whose kind restates S1: a warning names S1.

**Acceptance Scenarios**:

1. **Given** the judge suggested a kind for the item, **When** the developer presses `m`, **Then** the kind is prefilled with that suggestion.
2. **Given** the judge made no suggestion for the item (for example its project is unknown, so the judge is off for it) and an AI judge is configured, **When** the developer presses `m`, **Then** SpecForge shows "suggesting…", asks the judge for a kind only, and prefills the field with the answer.
3. **Given** no AI judge is configured, or that call fails or times out, **When** the developer presses `m`, **Then** the kind field is empty with a short example hint, and never holds the question's text.
4. **Given** a new rule that overlaps an existing enabled rule in the same list or the shared list, **When** the developer saves it, **Then** SpecForge warns, shows the full kind and reply of both the new and the existing rule, and the developer can still save or cancel.

---

### User Story 6 - The judge trusts the adapter's reading of the input box (Priority: P2)

The judge is given the adapter's own reading of the agent's input box (empty, not empty, or unknown) as a fact, and is told to trust it over its own reading of the screen.

**Why this priority**: This is finding P18. A misread "pending input" can block a valid auto reply; it did not cause a wrong send, so it ranks below the P1 stories.

**Independent Test**: With the claude preset, leave a waiting turn whose input box is empty and whose screen still shows the developer's earlier, sent reply. Run the judge and read its reason and the facts.

**Acceptance Scenarios**:

1. **Given** an agent whose adapter reports the input box empty and whose screen shows an earlier, already sent reply, **When** the judge decides, **Then** it does not report pending input.
2. **Given** an adapter that cannot read the input box, **When** the judge decides, **Then** the fact says "unknown" and the judge falls back to its own reading of the screen.
3. **Given** the adapter reports text in the input box, **When** the judge decides, **Then** the fact says the box is not empty.

---

### Edge Cases

- `tasks.md` exists but has no task lines at all: the facts say it has no tasks (0/0), not "all done".
- `tasks.md` cannot be read (permissions, broken link): the facts say it could not be read, with the reason, as today.
- The feature itself is unknown (no feature for the agent's folder): the facts say so, as today.
- "Send now" when the developer has already replied in this turn by other means: nothing is sent (one reply per turn, 007).
- "Send now" when another SpecForge action is running: refused as for a developer reply, and SpecForge says so.
- A rule change while a judge call is already running for an item: that item is judged again at most once after the call ends, not twice in parallel.
- Several rule changes in quick succession: each waiting item the changed list applies to is judged again once per change; a change that ends with the same rules as before (save then undo) still counts as a change.
- A rule change while 5 auto replies in a row have already been sent to an agent: its item is judged again but not answered automatically (the limit holds).
- A suggestion that arrives after the save flow was cancelled, or after the item stopped waiting, is dropped: nothing is prefilled, saved or sent.
- The developer edits S1's kind or reply: it stays the built-in rule for marking; restore does not undo the edit.
- The project becomes known again (the worktree is registered again): the item's judge line follows the new state on its next turn.
- Two kinds share most words but mean opposite things ("Should I run the tests?" vs "Should I not run the tests?"): the warning is shown with both rules in full, and the developer saves anyway.
- Two kinds mean the same but share few words: no warning is shown; the warning is a hint, not a guard.

## Requirements *(mandatory)*

### Functional Requirements

**Task facts (P11, D2)**

- **FR-001**: The facts MUST tell apart: no feature folder yet; a feature folder without `tasks.md`; `tasks.md` with no tasks; `tasks.md` with N of M tasks done and a next task; every task done (M of M); and a feature folder or `tasks.md` that exists but cannot be read.
- **FR-002**: When tasks remain, the facts MUST show the progress (N/M) and the next task.
- **FR-003**: A feature without a folder yet MUST NOT be reported as "could not be read"; the facts MUST say there is no feature folder yet. A folder that exists but cannot be read MUST still be reported with its reason.
- **FR-004**: The judge prompt MUST carry the same distinction as the facts line (FR-001), in the same words or the same meaning.

**Saving a rule from a waiting item (P16)**

- **FR-005**: After a rule is saved from a waiting item (with `m`, or with the offer after `t`) and the item is still waiting, SpecForge MUST ask "Send '<reply>' to this agent now? [Send] [Not now]", with the saved rule's reply.
- **FR-006**: Send MUST go through the same confirmation and delivery checks as a developer reply (006/007): the item's state, its completion sequence, the screen check, and an audit record written before sending. It MUST be delivered at most once.
- **FR-007**: The audit record of a Send MUST identify the rule, the item and the agent, and MUST record the action as authorized by the developer, not by the judge.
- **FR-008**: Not now MUST send nothing, by the developer or by the judge, in the item's current turn: the item MUST keep waiting and MUST NOT be judged again in that turn (FR-009 skips it). The agent's later turns MUST be judged with the new rule.

**Re-judging after a rule change (P16)**

- **FR-009**: When the rules change (a rule added, edited, enabled, disabled, deleted or restored), SpecForge MUST judge again, once per change, each item that is still waiting, has the judge on, and is covered by the changed list: every such item for a change to the shared list, and only the items of that project for a change to a project's list. An item whose developer chose Not now (FR-008) MUST be skipped until its agent's next turn.
- **FR-010**: A re-judge MUST keep the 5-in-a-row limit, the one-reply-per-turn rule and every 007 safety check, and MUST NOT run for items that are no longer waiting.
- **FR-011**: After a rule saved from an item, the developer's Send or Not now choice (FR-005) MUST be made before that item is judged again, so the item never gets both an auto reply and the developer's Send.

**Unknown project (P15, D3)**

- **FR-012**: An item whose project is unknown MUST show the judge line "judge: off (project unknown)" when the judge is on for at least one project. With the judge off for every project, no judge line is shown, as today.
- **FR-013**: `m` on such an item MUST say, before the developer chooses where to save, that the project is unknown and so only the shared list (all projects) is offered.
- **FR-014**: When an item loses its placement (for example its worktree is removed and it becomes an agent outside registered projects), SpecForge MUST drop its earlier judge mark and show FR-012's line.

**Starter rule (P17)**

- **FR-015**: The rules view MUST mark the starter rule S1 as built-in.
- **FR-016**: Deleting S1 MUST ask first and MUST offer to disable it instead.
- **FR-017**: The rules view MUST offer a "restore starter rules" action. It MUST re-add S1 with its original kind and reply, enabled, when S1 is missing, and MUST NOT change any other rule.
- **FR-018**: When S1 is present (in any state, edited or not), restore MUST NOT overwrite it, and MUST say that it is already present.
- **FR-019**: Restore MUST write a `rule` audit record, as every rule change does.

**Rule kind and overlap (P15)**

- **FR-020**: When a rule is made from an item, the kind field MUST be prefilled with the judge's suggested kind for that item. It MUST NEVER be prefilled with the item's question text. When no suggestion can be had (FR-021), the field MUST be empty with a short example hint (for example "e.g. asks whether to continue with the next task").
- **FR-021**: A suggested kind is a general description of the kind of question, not the question itself. The judge MUST be asked for one when it decides on a waiting item. When `m` is pressed on an item without a suggestion and an AI judge is configured, SpecForge MUST ask the judge for a kind only, show "suggesting…" meanwhile, and fall back to FR-020's empty field when the call fails or exceeds the judge's timeout. This call MUST NOT decide on the item or send anything; it is allowed for an item whose project is unknown.
- **FR-022**: Saving a rule MUST warn when the new rule overlaps an enabled rule in the same list or in the shared list. Overlap MUST be decided locally, with no model call: the new kind shares most of its meaningful words with the existing rule's kind, or the two replies are identical. The warning MUST show, for the new rule and every overlapping rule, its id, list, full kind and full reply, so the developer can judge differences in meaning that shared words hide (for example "Should I run the tests?" vs "Should I not run the tests?"). The developer MUST be able to save anyway or cancel.

**Input box fact (P18)**

- **FR-023**: Each adapter MUST report its reading of the agent's input box as one of: empty, not empty, unknown. An adapter that cannot tell MUST report unknown.
- **FR-024**: The judge MUST be given that reading as a fact, and told to trust it over its own reading of the screen when it is empty or not empty.
- **FR-025**: The facts shown in the inbox details MUST include the input box reading.
- **FR-026**: The input box reading MUST be taken by the adapter, not by the core; the core MUST NOT contain agent-specific screen parsing for it.

### Key Entities

- **Task facts**: what SpecForge knows about a feature's tasks for the judge and the inbox: folder state, `tasks.md` state, done count, total count, next task.
- **Input box reading**: the adapter's report on the agent's input box (empty, not empty, unknown), given to the judge as a fact.
- **Starter rule**: the built-in shared rule S1, with a fixed original kind and reply, marked as built-in and restorable.
- **Suggested kind**: the judge's general description of the kind of question a waiting item asks, used to prefill a new rule.
- **Rule change**: any add, edit, enable, disable, delete or restore in a rules list; it triggers one re-judge of the waiting items that list applies to.
- **Send-now action**: the developer-authorized delivery of a just-saved rule's reply to the item it was saved from.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: For the four task states (no folder, no `tasks.md`, 3/8, 8/8), the facts line and the judge prompt differ for every pair, in 4 of 4 synthetic features.
- **SC-002**: Saving a project rule with `m` on a waiting item and choosing Send delivers the reply exactly once, with an audit record authorized by the developer, in 10 of 10 repeated runs of the test case.
- **SC-003**: Choosing Not now sends nothing in 10 of 10 repeated runs of the test case, and the next matching turn is answered by the new rule.
- **SC-004**: After a rule change, each item still waiting that the changed list applies to is judged again exactly once; no item of another project (for a project-list change) and no item that has stopped waiting is judged.
- **SC-005**: An item with an unknown project shows "judge: off (project unknown)", and `m` on it explains the shared-only choice, in every test case, the D3 case (worktree removed) included.
- **SC-006**: Deleting S1 always asks first and offers Disable; after a delete, restore brings S1 back with its original kind and reply, and leaves every other rule byte-for-byte unchanged.
- **SC-007**: No rule made from an item has the item's question text as its prefilled kind.
- **SC-008**: With the input box empty and an earlier reply visible on the screen, the judge does not report pending input in the playground's P18 case (best-effort; see Assumptions).
- **SC-009**: All existing offline suites and live checks still pass.
- **SC-010**: The maintainer saves at least one rule with Send during dogfooding, and accepts the slice.

## Assumptions

- "The offer after `t`" is the existing prompt to save a rule after the developer replies with `t`. When that reply already answered the item, the item is no longer waiting, so FR-005 does not apply.
- `m` on an unknown-project item explains and offers the shared list rather than refusing; the acceptance asks for an explanation of the shared-only choice. Refusing until the project is known is not needed.
- D2 and D3 follow the proposals in 016's verification record: say "no feature folder yet", and drop the judge mark when an item loses its placement.
- The starter rule's original kind and reply are those shipped today (S1: "Yes, continue with the next task in tasks.md."). Only S1 is a starter rule today; "restore starter rules" restores every starter rule, which is S1.
- The id S1 stays reserved for the starter rule, so restore never collides with a rule of the developer.
- A rule change that triggers a re-judge is one save, edit, toggle, delete or restore by the developer, in any SpecForge tab that sees it.
- The claude preset can already tell an empty input box (008 `start_ready`); planning validates that it can be reused for a waiting turn (constitution VII). Other adapters report unknown until they learn to tell.
- Best-effort components (constitution VI), with their expected limitations stated here so the reviews judge against them:
  - **The judge's use of the input-box fact** is prompt behaviour. The judge may still misread the screen when the fact is unknown, and a model may on rare occasions not follow the instruction to trust the fact. FR-024 is met when the fact is given and the instruction is in the prompt; SC-008 is checked on the P18 case.
  - **The suggested kind** comes from the judge and may be too narrow or too broad. The developer edits it before saving.
  - **The overlap warning** is a hint from a wording comparison: it may miss an overlap between kinds written very differently, and may warn about rules that only look alike (for example ones that differ by a "not"). It shows both rules in full so the developer decides, and it never blocks a save.
  - **The adapter's input-box reading** may report unknown, or empty, for an unusual screen; the 007 screen check before any send still applies.
- Tests use isolated registry, rules and state folders and synthetic projects, as in earlier slices.
- *(Added at planning, research R2 and R5.)* "An AI judge is configured" means: the item's project has the judge on with the `ai` judge, or, for an item whose project is unknown, at least one project has the judge on with the `ai` judge. The kind-only call then sends the same masked screen and facts as a judge call.
- *(Added at planning, research R5.)* "judge: off (project unknown)" is shown when the judge is on for at least one project. With the judge off for every project, items show no judge line, as today.
- *(Added at planning, research R4.)* The offer after `t` follows a reply that was already sent, so its item is no longer waiting: in practice the "Send now" step follows `m` only.

## Out of Scope

- Colours and layout of the new lines and marks (slice D), including the built-in rule's styling and a `Built-in` separator in the rules view.
- The `?` help page text about S1 (slice D, P4).
- New judge back ends.
- The other refinement slices (A, C, D) from the 2026-12-19 playground.

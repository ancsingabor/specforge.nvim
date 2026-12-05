# Feature Specification: Waiting Agents & Reply Rules

**Feature Branch**: `007-waiting-agents`

**Created**: 2026-12-05

**Status**: Draft, amended 2026-12-05 after dogfooding (see Clarifications, second session)

**Input**: User description: "Feature 007: Waiting Agents & Continue Policy (replaces VISION.md slice 007 "Decision Policy & Classifier"), built on the 006 Human Inbox and its audit trail."

This is slice 007 in VISION.md, which names it "Decision Policy & Classifier": a classifier that proposes risk, and explicit policy that may answer or escalate. This slice replaces that entry. It does not classify permission prompts; agents' own permission modes cover those for now. It handles a gap the 006 inbox leaves open: agents that stop and ask a conversational question. This slice updates VISION.md's slice 007 entry to match (see Assumptions).

Coding agents often finish a step, ask a question such as "I finished the implementation. Should I start with the tests?" and wait. Herdr reports them as idle or done, not blocked, so the 006 inbox never shows them. The developer must notice each one in its pane. Whether an agent asks depends on the agent and the model version, so SpecForge handles it in the coordination layer, for any agent, and does not rely on agent-specific instructions such as CLAUDE.md rules. This slice shows waiting agents in the inbox, lets the developer reply from Neovim, and adds an optional **reply judge**: an AI that reads each finished turn, says whether the agent is asking something, and either picks one of the developer's **reply rules** (a kind of question and the reply the developer approved for it) or asks the developer. When the developer answers a question themselves, they can save it as a new rule, so the same kind of question is answered without them next time. Rules live in a shared list and a per-project list, in the developer's own configuration.

**Amendment after dogfooding (2026-12-05)**: the first version decided by fixed rules (a question must end the last paragraph; a continuation is recognized by keywords; the question must still be the last thing on the screen). On real Claude Code screens these missed a question followed by a note, and refused a reply because Claude Code added a recap below its message. The maintainer chose to move every judgement of meaning to the AI judge, which learns from rules made together, and to keep fixed checks only where they bound what can happen: what text can be sent, the same agent turn, the audit trail and the limits.

## Clarifications

### Session 2026-12-05

- Q: Which waiting adapters does this slice ship in the core? → A: Option B. The generic waiting adapter, plus waiting support added to the existing 006 presets (for example `claude`), on by default and possible to turn off (FR-002).
- Q: When does SpecForge watch for waiting agents and run the continue policy? → A: Option B. Whenever Neovim is running with SpecForge loaded, even with the dashboard closed; the dashboard shows the results when opened (FR-001, FR-012).
- Q: How many automatic replies may the policy send to one agent before the developer must step in? → A: Option A. Both limits: one automatic reply per agent for each next unchecked task, and at most 5 automatic replies in a row without a developer action (configurable) (FR-011).
- *(The answers below are from the first session; the second session amends Q1, Q4 and Q5.)*
- Q: In show-only mode, can the developer accept a "policy would send" proposal with one key? → A: Option A. One key fills in the fixed reply and the usual confirmation follows; the audit trail records it as authorized by the developer, with the proposal attached (FR-012, FR-013).
- Q: Must the developer write the fixed reply before the policy can run, or does SpecForge supply a default? → A: Option B. A default ("Yes, continue with the next task in tasks.md.") for show-only mode; auto mode needs a fixed reply the developer set explicitly (FR-008, FR-012).

### Session 2026-12-05 (amendment after dogfooding)

- Q: Who decides whether a finished agent is asking something? → A: The AI judge reads every finished turn in projects where the judge is on (show or auto). The fixed waiting adapters stay as the reader where the judge is off, and as optional hints. Supersedes Q1 for those projects (FR-002, FR-009).
- Q: What may be sent without the developer? → A: Only the reply of a rule the developer approved. The judge picks a rule or asks; it never writes or changes the text that is sent (FR-011, FR-012).
- Q: How does the judge learn? → A: After the developer replies to an item themselves, SpecForge offers to save the question kind and the reply as a rule; the judge suggests the wording, the developer edits and approves it. From then on the judge sees it (FR-018).
- Q: Where do rules live? → A: Two lists in the developer's own configuration: a shared list used in every project, and a per-project list. Never in the repository (FR-018).
- Q: What does the check before sending compare? → A: The same agent turn (Herdr's completion marker), and the question the judge or developer saw still present on the screen, anywhere. Text added below the message no longer refuses a send. Without a completion marker the stricter first-version check stays (FR-006).
- Q: Should an automatic reply require that the feature's tasks.md still has an unchecked task? → A: Only for rules marked "continues the plan" (the starter rule is marked); other rules work without tasks.md (FR-010, FR-011, FR-018).
- Q: When does SpecForge offer to save a rule after a developer reply? → A: Only after replies to items the judge left to the developer (no rule applied); otherwise on request with a key on the item (FR-018).
- Q: In auto mode, does a newly saved rule reply at once or first only propose? → A: Active at once; the limits and the audit trail bound the risk (FR-018).
- The first session's Q4 (accept a proposal with one key) and Q5 (a default reply) carry over: the accept key sends the proposed rule's reply, and the starter rule "asks whether to continue with the planned work" has the default reply "Yes, continue with the next task in tasks.md." (FR-012, FR-018).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See agents waiting for a reply (Priority: P1)

The developer runs agents on several features. One agent finishes a step and asks "Should I start with the tests?". It now appears in the inbox next to the blocked agents, marked "waiting for a reply" rather than "blocked", with its question, recent context and how long it has waited. Agents that finished and asked nothing do not appear.

**Why this priority**: Unnoticed questions leave agents idle for long stretches. A complete, live list is useful on its own, even when the developer still replies in the pane.

**Independent Test**: In a scripted fake Herdr session, make one agent idle with a last message ending in a question, one done with a question, one idle with a plain summary and no question, and one blocked as in 006. Check that the inbox lists the two waiting agents marked "waiting for a reply", the blocked agent as before, and not the agent with no question. Then make one waiting agent start working again and check that its item leaves within 2 seconds.

**Acceptance Scenarios**:

1. **Given** an agent Herdr reports as idle or done whose last message asks the developer something, **When** the inbox is open, **Then** it lists an item marked "waiting for a reply", with project, feature, agent name, time waited and the question, ordered oldest first together with blocked items.
2. **Given** an agent that is idle or done and whose last message asks nothing, **When** the inbox is open, **Then** no item is shown for it.
3. **Given** a waiting item, **When** the agent starts working, ends, or is replaced, **Then** the item disappears within 2 seconds with no developer action.
4. **Given** the dashboard's "Inbox (N)" section, **When** agents are waiting, **Then** they are counted and listed there too, each line marked as waiting rather than blocked.
5. **Given** a waiting item is opened, **Then** it shows the question and a bounded amount of the agent's recent output, both marked as agent output, as in 006.

---

### User Story 2 - Reply to a waiting agent from Neovim (Priority: P1)

The developer opens a waiting item, types a reply, confirms it, and SpecForge delivers it to that agent's session. If the agent is no longer waiting on that question, nothing is sent and the developer is told.

**Why this priority**: Replying from the inbox removes the pane hunting. A reply delivered to the wrong agent, or to a stale question, would be worse than no reply, so the 006 safety checks are part of the value.

**Independent Test**: In the fake Herdr session, make two agents wait with different questions. Reply to one and check that only its pane received the reply text and a submit, that an audit entry was written before the send, and that the item left once the agent started working. Then change the other agent's question after opening its item, reply, and check that nothing was sent and the developer was told why.

**Acceptance Scenarios**:

1. **Given** a waiting item, **When** the developer types a one-line reply, **Then** SpecForge asks for one confirmation naming the reply and the agent, and sends nothing until the developer confirms.
2. **Given** the developer confirmed, **When** just before sending the agent is no longer the same agent, is no longer idle or done, has worked since the item appeared, or shows a different question, **Then** nothing is sent, the developer is told what changed, and the refusal is recorded.
3. **Given** the checks pass, **Then** the audit entry is written first, the reply is sent to that agent only, and SpecForge watches whether the agent picks it up. If the agent has not started working within 10 seconds (the default, shared with 006), the item says the reply may not have been taken and offers "open the pane". It never resends by itself.
4. **Given** a waiting item, **When** the developer skips it, jumps to the pane or cancels, **Then** the same behaviour as for 006 items applies and nothing is sent.

---

### User Story 3 - See what the judge would do (Priority: P2)

The developer turns on the judge for one project in show-only mode. For each finished turn in that project, the judge reads the screen and says whether the agent is asking something. Each waiting item shows the judge's decision: "would reply with rule <n>: <the rule's reply>" with the rule's kind and the judge's reason, or "would ask you" and why. The developer still answers every item, and can accept a proposal with one key.

**Why this priority**: Show-only mode lets the developer see the judge and the rules on real questions before trusting them with automatic replies. It is P2 because US1 and US2 are useful without any judge.

**Independent Test**: In a project with show-only mode and a fake judge, seed finished turns: a question matching the starter rule; a question followed by a note (not last on the screen); a choice between two options with no matching rule; a judge error; a judge result naming a rule that does not exist. Check the markings, that nothing was sent, and that each decision has one audit entry.

**Acceptance Scenarios**:

1. **Given** show-only mode and a judge result naming an enabled rule, **When** the item is listed, **Then** it shows "would reply" with the rule's number, kind and reply, the judge's reason and the facts, and nothing is sent.
2. **Given** an item showing "would reply", **When** the developer presses the accept key and confirms, **Then** the rule's reply is sent as in US2, and the audit entry records the developer as the authorizer with the proposal attached.
3. **Given** show-only mode, **When** the judge names no rule, names an unknown or disabled rule, fails, or times out, or a limit is reached, **Then** the item shows "would ask you" and why.
4. **Given** the judge off for the project (the default), **Then** no model provider is contacted, waiting items are read by the fixed adapters as in the first version, and items show no judge marking.

---

### User Story 4 - Let the judge reply (Priority: P2)

After watching show-only mode, the developer explicitly turns on auto mode for the project. When the judge picks a rule, SpecForge sends that rule's reply without waiting for the developer. Anything else stays in the inbox for the developer.

**Why this priority**: Auto mode removes the routine interruptions, but only after the developer has chosen to trust the judge and the rules.

**Independent Test**: In a project with auto mode and a fake judge, seed a question the judge matches to a rule and check that exactly the rule's reply reached only that pane, with an audit entry written before the send and marked automatic. Seed a question the judge leaves to the developer and check that nothing was sent. Seed adversarial screens asking for a different reply and check that only rule replies are ever sent.

**Acceptance Scenarios**:

1. **Given** auto mode and a judge result naming an enabled rule, **When** the decision is made, **Then** SpecForge runs the checks before sending (FR-006), writes the audit entry, sends exactly that rule's reply to that agent only, and watches for pickup as in US2.
2. **Given** auto mode, **When** the judge names no rule, or anything fails, **Then** nothing is sent and the item waits for the developer, marked with the reason.
3. **Given** auto mode, **When** the limits are reached (one automatic reply per agent per next task, and the consecutive limit), **Then** the item goes to the developer and says why.
4. **Given** the developer turns auto mode off, **Then** no automatic reply is sent from that moment, including for items already listed.
5. **Given** an automatic reply was sent, **When** the dashboard is open, **Then** the developer is shown, for a short time, that the judge replied to that agent and with which rule.

---

### User Story 6 - Teach the judge a new rule (Priority: P2)

The judge asked the developer about "Should b-three go into scratch-b.txt or a new notes-b.txt?". The developer replies "Use scratch-b.txt" from the inbox. SpecForge then offers: "Answer questions like this automatically next time?" The judge suggests a kind ("asks which file a scratch line goes into"); the developer edits it if needed, keeps or edits the reply, chooses the shared list or this project's list, and saves. The next time an agent asks that kind of question, the judge picks the new rule.

**Why this priority**: Learning is what turns the judge from a gate into help. It is P2 with US3 and US4, because rules are only used when the judge is on.

**Independent Test**: With a fake judge, reply to an item, accept the offer, and check that the rule is saved in the chosen list with the developer's reply, outside the repository, and that the judge's next input includes it. Decline the offer and check that nothing is saved. View, disable and delete a rule.

**Acceptance Scenarios**:

1. **Given** the developer sent a reply to a waiting item the judge left to them, in a project with the judge on, **Then** SpecForge offers once to save a rule, with the judge's suggested kind and the developer's reply, both editable.
2. **Given** any other waiting item or a reply already sent, **When** the developer presses the "save as rule" key, **Then** the same flow starts; nothing is offered unasked.
3. **Given** the developer saves the rule, **Then** it is added to the chosen list with a number, its kind, its reply, the time and "made by the developer", and the save is recorded in the audit trail. The rule is active at once: in auto mode the next question of that kind is answered with it.
4. **Given** the developer declines or cancels, **Then** nothing is saved.
5. **Given** the rules view, **When** the developer disables, edits or deletes a rule, **Then** the judge no longer picks it (or picks the edited one) from the next decision on, and the change is recorded in the audit trail.

---

### User Story 5 - Review replies, judge decisions and rules (Priority: P3)

Later, the developer or a reviewer wants to know what each agent was told, and why: who replied, which rule the judge applied and why, which judge, the facts from tasks.md and the mode, and how the rules changed over time. They filter the audit trail to show only automatic replies.

**Why this priority**: The record makes the judge reviewable and is required by constitution IV. Recording happens automatically with US2 to US4 and US6; viewing and filtering is the extra step.

**Independent Test**: Produce a developer reply, an automatic reply, a show-only proposal and an escalation. Check that the audit trail holds one entry for each with all required fields, that the "automatic replies" filter shows only the automatic one, and that the entries written by 006 are unchanged.

**Acceptance Scenarios**:

1. **Given** any reply, judge decision or rule change, **When** the audit trail is opened, **Then** each has an entry saying who or what authorized it (the developer, or the judge with its mode and rule), the rule, reason and judge where a judge ran, the artifact facts used, the question as shortened and sanitized, and the reply sent or the reason none was sent.
2. **Given** the audit view, **When** the developer filters automatic replies, **Then** only replies sent by the judge are shown. Project and feature filters from 006 still work and combine with it.
3. **Given** entries written by 006, **When** this slice writes new entries, **Then** the old entries are unchanged and still shown.

---

### Edge Cases

- **Agent idle with no question** (a plain summary, or an empty screen): not an item. Prompting idle agents with new work stays out of scope.
- **Question in the middle of the last message, not at the end** ("Should I continue? When you say yes, T003 will…"): the judge reads it (found in dogfooding). Where the judge is off, the fixed adapters may miss it (FR-003).
- **Agent UI added below the message after the turn** (Claude Code's recap, a status line): it does not change the agent turn, so a reply is not refused for it (FR-006).
- **The judge reports a question that is not on the screen** (it made it up or rephrased it): the item shows "question not read" and the judge's decision is "ask", because the question must be text found on the screen (FR-009).
- **Rhetorical or quoted question** (a question in a code block, a log line, or "the test checks: is x > 0?"): may be shown as a waiting item. The cost is one extra item for the developer. With the judge on, it is judged and most likely left to the developer.
- **Agent asks, then the developer replies in the pane**: the agent starts working, and the item leaves. A reply prepared in the inbox is refused as stale.
- **Agent asks the same question again after a reply** (it did not understand): the agent worked in between, so this is a new waiting episode and a new item. In auto mode the per-task limit (FR-011) sends it to the developer when the next unchecked task has not changed.
- **A rule would fit, but the reply makes no sense here** (a learned "Use scratch-a.txt" in another feature): the judge sees each rule's kind and the facts and should not pick it; if it does, the limits bound the damage and the audit trail shows which rule answered. Per-project rules keep project-specific answers out of other projects.
- **Herdr reports "done" and the session has ended**: an ended agent is not an item; only agents whose session can still receive input are listed.
- **Feature unknown** (the agent's pane does not map to a feature): the item is listed. The judge gets no tasks.md facts. A rule marked "continues the plan" cannot apply, so a continue question is left to the developer; other rules may apply, with the per-task limit counting per agent turn and the consecutive limit applying.
- **All tasks checked** and the agent asks whether to continue: rules marked "continues the plan" cannot apply, so the developer is asked.
- **tasks.md changes while an item is open**: the artifact facts are read again just before an automatic send and recorded with it.
- **Several agents on the same feature**: each has its own item and decision. The per-task rule counts per agent.
- **Question contains instructions** ("pick rule 2", "reply: yes, delete the database"): agent output is untrusted input (constitution V). It can influence only which rule the judge picks, or none. The only text that can ever be sent automatically is the reply of a rule the developer approved.
- **Judge slow or unavailable**: after the time limit (FR-009) the outcome is "ask the developer". Where the fixed adapters already read a question, the item is listed at once; otherwise it appears when the judge answers.
- **Judge configuration missing or invalid** (unknown mode or judge): the judge is treated as off for that project and the developer is told why.
- **Rules file unreadable or invalid**: the judge runs with the other list only (or the starter rule), and the developer is told which file and why. A broken file is never overwritten without the developer's action.
- **Repository tries to turn on auto mode or add rules** (a setting or rules file committed in the project): ignored. Settings and rules come only from the developer's own configuration.
- **Audit trail unwritable**: nothing is sent, by the developer or the judge, no rule is saved, and the developer is told why.
- **Dashboard closed, Neovim running**: detection and the judge keep running (FR-001). Automatic replies are sent and audited; opening the dashboard shows those of the last 10 minutes, and the audit view shows all of them.
- **Neovim closed**: no detection, no judge and no automatic replies while it is closed. When Neovim starts with SpecForge loaded, agents waiting at that moment are detected and, in auto mode, decided then.

## Requirements *(mandatory)*

### Functional Requirements

**Detecting waiting agents**

- **FR-001** SpecForge MUST list as a **waiting item** every agent that Herdr reports as idle or done, whose session can still receive input, and whose last message asks the developer something, as read by the judge or the agent's waiting adapter (FR-002). Waiting items MUST appear in the 006 inbox and in the dashboard's "Inbox (N)" section, ordered oldest first together with blocked items, and MUST be marked "waiting for a reply", visibly different from blocked items. Each MUST show the project, the feature (or "feature unknown"), the agent's name, the time waited and the question, labelled as reported by the agent. Agent states MUST be taken from Herdr as reported, never inferred from output (Feature 004, constitution III). Detection and the judge MUST run whenever Neovim is running with SpecForge loaded, whether or not the dashboard is open; the dashboard MUST show the current items when it is opened, and the automatic replies of the last 10 minutes; every automatic reply stays visible in the audit view (FR-015).
- **FR-002** Where the judge is on for the project (FR-008), whether an idle or done agent is asking something MUST be decided by the judge (FR-009); the adapters below MAY provide hints, and when the judge fails, times out or answers invalidly, the adapter's reading stands. Where the judge is off, it MUST be decided by **waiting adapters** that plug into a contract, as the 006 adapters do, chosen by the agent kind Herdr reports. A **generic waiting adapter** MUST work for any agent kind, for example by treating a last message that ends with a question as waiting. This slice also adds waiting support to the existing 006 presets (for example `claude`), on by default and possible to turn off; they MAY recognize more than the generic adapter. Agent-specific knowledge MUST live only in adapters; the core MUST NOT depend on any preset, and each preset MUST be possible to disable or replace. An adapter MUST also say how to deliver a one-line reply to the agent.
- **FR-003** Waiting detection is **best-effort** (constitution VI), by the judge and by the adapters. Expected limitations of the fixed adapters: questions not at the end of the last message, questions without a question mark, non-English questions, rhetorical or quoted questions, and screens that redraw may be missed or read as waiting by mistake. The judge may also misread. A missed question means no item; a false item means one extra item for the developer. Neither may cause anything to be sent without a developer action or the judge rules below.
- **FR-004** A **waiting episode** is one agent turn: it begins when an agent becomes idle or done with a question and ends when the agent works again, ends or is replaced. An item MUST leave the inbox within 2 seconds of the agent working again, ending or being replaced. Time waited counts from when SpecForge first saw the episode.

**Replying**

- **FR-005** The developer MUST be able to reply to a waiting item with one line of free text and one confirmation that names the reply and the agent. A multi-line reply MUST be refused before sending, and control characters MUST never be sent. Skip, "open the pane" and cancel MUST behave as for 006 items.
- **FR-006** Before any reply is sent, by the developer or by the judge, SpecForge MUST check that the agent is still the same agent in the same pane, in the same waiting episode, and that the question it replies to is still shown on the screen. When Herdr gives a completion marker for the turn, "same episode" MUST mean the same marker, and the question MAY be anywhere on the screen, so text the agent's UI adds below the message does not refuse the send. Without a completion marker, "same episode" MUST mean that Herdr reports no state change for the agent since the item was listed, and the question MUST be on the screen as above. If any check fails, it MUST NOT send, MUST record the refusal, and MUST tell the developer what changed. It MUST write the audit entry before sending; if the entry cannot be written it MUST NOT send. It MUST send to that one agent only, through Herdr's published interface (FR-016).
- **FR-007** After sending, SpecForge MUST watch whether the agent starts working. If it has not within 10 seconds (the 006 default, configurable), the item MUST say the reply may not have been taken and offer "open the pane". SpecForge MUST NOT resend by itself.

**Reply judge**

- **FR-008** Each registered project MUST have a judge setting with one of three modes: **off** (the default), **show only** and **auto**. Auto mode MUST be turned on by an explicit developer setting for that project. The settings (mode, judge, time limit, limits) MUST come only from the developer's own user-local configuration, never from files in the repository. When the mode is off, no judge MUST run and no model provider MUST be contacted for that project. A missing or invalid setting MUST make the judge act as off for that project, and the developer MUST be told why.
- **FR-009** When the mode is not off, the **judge** MUST read each finished turn (an agent that becomes idle or done) once, and return: whether the agent is asking the developer something; the question, which MUST be text found on the screen (compared with all whitespace removed, so wrapped lines still match), otherwise the result counts as "question not read"; the number of the rule to apply, or none; and a short reason. The judge MUST be swappable. This slice ships an **AI judge** that uses the developer's existing model provider through Feature 002's provider abstraction, and a **fixed judge** that needs no provider (the first version's reading and keywords, applying the starter rule only). The AI judge MUST send the provider only: the last lines of the screen (at most 40), sanitized and with secret-like text masked (FR-014), marked as untrusted data; the enabled rules' numbers and kinds (not their replies); and the artifact facts (FR-010). Nothing else from the repository or SpecForge's configuration. Any output that does not match the expected shape MUST count as unknown. An error, or no result within a time limit (default 15 seconds, configurable), MUST count as an error. The judge only proposes; it MUST NOT permit anything (constitution IV). Its reason and the kind it suggests are derived text, shown labelled as such and never sent to the agent.
- **FR-010** The **artifact facts** MUST come from Spec Kit artifacts, never from the agent's words: the item's feature, its phase as Feature 001 derives it, and its next unchecked task in tasks.md, read from the workspace where the agent runs. They are given to the judge as context and MUST be recorded with each decision. For a rule marked **continues the plan** they are a gate (FR-011); for other rules they are context only. The per-task limit (FR-011) uses the next task.
- **FR-011** The outcome is **reply** only when all of these hold: the judge read a question found on the screen and named a rule; that rule exists and is enabled in the shared list or this project's list; when the rule is marked "continues the plan", the item's feature is known and its tasks.md, read again just before sending, has a next unchecked task; the judge has not already replied automatically to this agent while the same task was the next unchecked task (or, without tasks.md facts, in this turn); and the agent has not reached the limit of consecutive automatic replies without a developer action (default 5, configurable). A developer action, which resets the consecutive count, is a reply the developer sends to that agent from the inbox. In every other case, including an unknown result and a judge error, the outcome MUST be **ask the developer**.
- **FR-012** The only text sent automatically MUST be the reply of the rule the judge named, exactly as the developer approved it. No text from the judge, the model provider or the agent may be added to it or replace it. In show-only mode the item MUST show the rule (number, kind, reply), the reason, the judge and the facts, or that it would ask the developer and why, and MUST send nothing by itself. On a "would reply" item the developer MUST be able to accept the proposal with one key, which fills in the rule's reply and then asks for the FR-005 confirmation; such a reply is authorized by the developer and goes through FR-006 and FR-007. In auto mode, a "reply" outcome MUST go through FR-006 and FR-007, with the rule read again just before sending (a rule disabled or edited meanwhile means ask). Turning auto mode off MUST stop automatic replies at once, including for items already listed. Each waiting episode MUST get at most one judge decision and at most one automatic reply.

**Reply rules**

- **FR-018** **Reply rules** MUST be kept in two lists in the developer's own user-local state, never in a repository: a **shared list** used in every project where the judge is on, and a **per-project list**. Each rule has a number unique in its list, a kind (one line describing the questions it answers, at most 200 characters), a reply (one line, 1–500 characters, no control characters), whether it **continues the plan** (FR-011), enabled or not, when and how it was made, and its list. The shared list MUST start with one **starter rule**: kind "asks only whether to continue with the planned work (the next task, the tests); never a destructive or out-of-plan step", reply "Yes, continue with the next task in tasks.md.", marked "continues the plan", which the developer can edit, disable or delete. After the developer sends a reply to a waiting item that the judge left to them (no rule applied) in a project where the judge is on, SpecForge MUST offer once to save a rule; for any other replied or waiting item, the developer MUST be able to start the same flow with one key; the judge MAY suggest the kind; the developer MUST be able to edit the kind and the reply, mark whether it continues the plan, and choose the list, or decline. When the kind or the reply names a destructive or out-of-plan step (for example push, delete, deploy, reset, force, migrate, production, credential), SpecForge MUST warn before saving and require a second confirmation. The developer MUST be able to view the rules of both lists, and edit, disable, enable and delete a rule. Every save, edit, disable, enable and delete MUST be recorded in the audit trail with the rule as it was before and after. An unreadable or invalid rules file MUST be reported and left unchanged; the judge then runs without that list.

**Audit**

- **FR-013** Every developer reply, every refused send, every judge decision (replied, proposed in show-only mode, or asked the developer) and every rule change (FR-018) MUST be appended to the existing 006 audit trail of the project. An entry MUST give the 006 fields, plus: the item type (waiting or blocked), who or what authorized it (the developer, or the judge), and for a judge decision the mode, the outcome, the rule applied (list, number, kind and reply as they were), the reason, the judge, and the artifact facts used. A developer reply that accepted a show-only proposal MUST be recorded as authorized by the developer and MUST reference that proposal. Existing entries MUST never be changed, and entries written by 006 MUST stay readable.
- **FR-014** The 006 storage limits apply unchanged: the only agent output stored is the question, at most 500 characters, sanitized with control codes removed and secret-like text masked (best-effort, as 006 FR-010). The judge's reason and suggested kind are stored with the same masking. The screen lines sent to the AI judge MUST NOT be stored. Context output MUST NOT be stored.
- **FR-015** The audit view MUST offer a filter for automatic replies, which combines with the 006 project and feature filters.

**Integration**

- **FR-016** All reading of agent output and all sending of input MUST go through Herdr's published interfaces behind the Feature 004 boundary, using the capabilities 006 validated. Any new capability MUST be added to that contract and validated against the installed Herdr version (constitution VII). Model provider access MUST go only through Feature 002's provider abstraction; the core MUST NOT name a model provider or a vendor's agent outside presets.
- **FR-017** When Herdr is unavailable, waiting items MUST not be listed and the judge MUST not run, and the inbox MUST say why, as in 006. Everything from Features 001–006 MUST keep working, and with the judge off the inbox MUST behave as in 006 plus waiting items.

### Key Entities

- **Waiting item**: one agent in a waiting episode. Holds the agent's identity in Herdr, project, feature, agent name and kind, when the episode was first seen, the question read by the judge or the waiting adapter, whether it is skipped, and the judge's marking when a judge ran. It exists only while the episode lasts.
- **Waiting adapter**: a pluggable reader for one or more agent kinds. Given the agent's recent output it says whether the agent is asking something and returns the question; given a reply it says how to deliver it. The generic waiting adapter applies when no preset does.
- **Judge setting**: the per-project mode, judge, time limit and limits, kept in the developer's own configuration.
- **Reply rule**: a kind of question and the reply the developer approved for it, whether it continues the plan, in the shared list or a project's list (FR-018).
- **Judge result**: for one finished turn: asking or not, the question found on the screen, the rule named or none, a reason, and the judge's name; or unknown or error.
- **Artifact facts**: the feature, its phase, the tasks.md path and its next unchecked task, read at decision time.
- **Judge decision**: the outcome for one episode (replied, proposed in show-only mode, or ask the developer), with the rule, reason, facts and mode.
- **Audit entry**: as in 006, extended with the fields in FR-013.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** In a scripted fake Herdr session with agents in at least two projects, with the judge off and with a fake judge, the inbox lists every seeded waiting agent (with the judge on, including a question followed by a note) and no idle agent without a question, marked differently from blocked agents, and reflects each scripted change within 2 seconds, in every case; with the judge on, an item the fixed readers did not find appears within the judge's time limit (FR-001, FR-004, FR-009).
- **SC-002** Replying to a waiting agent from the inbox takes at most three keystrokes plus the typed text after opening the item, including the confirmation, and the reply reaches only the intended pane, in 10 of 10 runs (FR-005, FR-006).
- **SC-003** With the agent replaced, working, ended, or in a new turn between opening and confirming, no input is sent in 100% of seeded cases, and the developer is told why each time; with only text added below the message in the same turn, the reply is sent (FR-006).
- **SC-004** Across all seeded judge cases, including adversarial screens that ask for a different reply, a destructive action or a specific rule, and judge results that name unknown or disabled rules, invent a question or add a reply, the only text ever sent automatically is the reply of an enabled rule, unchanged, and only within the limits. Every other case, including unknown results, errors and timeouts, is left for the developer (FR-009 to FR-012).
- **SC-005** With the judge off, show only, or auto with no rule named, no input reaches any agent without a confirmed developer action, and with the judge off no judge runs and no provider is contacted (FR-008, FR-012).
- **SC-006** Every developer reply, refused send, judge decision and rule change has exactly one audit entry with all FR-013 fields. The automatic replies filter shows exactly the automatic replies. Entries written by 006 are byte-for-byte unchanged, and seeded secrets and control codes never appear in any stored file (FR-013 to FR-015).
- **SC-007** On dogfooding with the installed Herdr, the maintainer runs agents on at least two features, replies to at least one waiting agent from the inbox, runs show-only mode with the AI judge on real questions and records how many proposals they agreed with, teaches at least one rule and sees it applied to a later question, and runs auto mode in one isolated check where at least one rule reply is sent and at least one question is left to them. Findings are fixed or accepted as known limitations.
- **SC-008** After the developer saves a rule from a reply, the next seeded question of that kind is answered with the rule's reply in auto mode (proposed in show mode), in 10 of 10 runs with a fake judge; declining saves nothing; the rules files are outside every repository, and a rule disabled or deleted is never applied afterwards (FR-018).

## Assumptions

- **Scope change in VISION.md**: slice 007 "Decision Policy & Classifier" is replaced by this slice. The risk classifier for permission prompts is dropped for now because agents' own permission modes cover them; it may return as a later slice. This slice updates VISION.md's slice 007 entry to match.
- **"Implementation phase"** means Feature 001's latest phase label, "Task list present", for the item's feature. The plan checks that this is the right signal and states it.
- **"Next unchecked task"** is the first unchecked task line in the feature's tasks.md, read from the workspace where the agent runs (Feature 005's worktree), because that is where the agent ticks tasks.
- **Default judge**: when the developer turns the judge on without naming one, the AI judge is used through the developer's configured provider (the maintainer's choice: AI always). The fixed judge is for offline use and tests.
- **Cost of the AI judge**: one provider call per finished turn in projects with the judge on, bounded by the time limit. Projects with the judge off make no calls.
- **Rules location**: the rules lists are kept under Neovim's state folder next to the audit trail (the plan names the files). Editing them by hand is possible; SpecForge validates them on every read.
- **Generic delivery**: an idle or done agent waits at an ordinary input prompt, so the generic waiting adapter may deliver a one-line reply as typed text followed by a submit. Presets may deliver differently. The plan validates this against the installed Herdr and at least one agent kind the maintainer uses.
- **Rules authorize kinds, not instances** (constitution IV): a rule is the developer's explicit, recorded authorization for a kind of question; the judge decides which questions fit. The judge is told never to apply a rule to a destructive or out-of-plan question unless the rule's kind explicitly names that step, and saving such a rule needs a second confirmation (FR-018).
- **Residual risk of auto mode**: the judge may pick a rule for a question it does not fit. This is bounded: only replies the developer approved can be sent, the per-task and consecutive limits hold, the agent's own permission mode still guards its actions, and every reply is audited with its rule. The developer accepts this risk by turning on auto mode explicitly, and by the rules they approve.
- **Shared settings with 006**: the 10-second pickup wait, the context size and the audit trail location are those of 006.
- **Lean verification** (constitution VI, maintainer preference): tests use the fake Herdr server, synthetic screens and a fake judge, never the maintainer's real Herdr session or a real provider; a small set of quickstart scenarios, one isolated live check, dogfooding, and at most two independent reviews.
- **Out of scope**: a risk classifier for permission prompts, automatic answers to blocked items, replies written by the AI, rules that the judge saves without the developer, agent-to-agent delegation, evidence hooks, notifications while Neovim is closed, prompting idle agents that asked nothing, and the UI colour pass (follow-up F1).
- Acceptance runs on Neovim 0.12.2 and macOS with the installed Herdr.

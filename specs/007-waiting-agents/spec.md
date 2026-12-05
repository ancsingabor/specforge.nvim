# Feature Specification: Waiting Agents & Continue Policy

**Feature Branch**: `007-waiting-agents`

**Created**: 2026-12-05

**Status**: Draft

**Input**: User description: "Feature 007: Waiting Agents & Continue Policy (replaces VISION.md slice 007 "Decision Policy & Classifier"), built on the 006 Human Inbox and its audit trail."

This is slice 007 in VISION.md, which names it "Decision Policy & Classifier": a classifier that proposes risk, and explicit policy that may answer or escalate. This slice replaces that entry. It does not classify permission prompts; agents' own permission modes cover those for now. It handles a gap the 006 inbox leaves open: agents that stop and ask a conversational question. This slice updates VISION.md's slice 007 entry to match (see Assumptions).

Coding agents often finish a step, ask a question such as "I finished the implementation. Should I start with the tests?" and wait. Herdr reports them as idle or done, not blocked, so the 006 inbox never shows them. The developer must notice each one in its pane. Whether an agent asks depends on the agent and the model version, so SpecForge handles it in the coordination layer, for any agent, and does not rely on agent-specific instructions such as CLAUDE.md rules. This slice shows waiting agents in the inbox, lets the developer reply from Neovim, and adds an optional per-project continue policy. The policy may send one fixed reply that the developer chose when the question only asks whether to go on with the planned work.

## Clarifications

### Session 2026-12-05

- Q: Which waiting adapters does this slice ship in the core? → A: Option B. The generic waiting adapter, plus waiting support added to the existing 006 presets (for example `claude`), on by default and possible to turn off (FR-002).
- Q: When does SpecForge watch for waiting agents and run the continue policy? → A: Option B. Whenever Neovim is running with SpecForge loaded, even with the dashboard closed; the dashboard shows the results when opened (FR-001, FR-012).
- Q: How many automatic replies may the policy send to one agent before the developer must step in? → A: Option A. Both limits: one automatic reply per agent for each next unchecked task, and at most 5 automatic replies in a row without a developer action (configurable) (FR-011).
- Q: In show-only mode, can the developer accept a "policy would send" proposal with one key? → A: Option A. One key fills in the fixed reply and the usual confirmation follows; the audit trail records it as authorized by the developer, with the proposal attached (FR-012, FR-013).
- Q: Must the developer write the fixed reply before the policy can run, or does SpecForge supply a default? → A: Option B. A default ("Yes, continue with the next task in tasks.md.") for show-only mode; auto mode needs a fixed reply the developer set explicitly (FR-008, FR-012).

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

### User Story 3 - See what the continue policy would do (Priority: P2)

The developer turns on the continue policy for one project in show-only mode, keeps the default fixed reply ("Yes, continue with the next task in tasks.md.") or sets their own, and picks a labeller. For each waiting item in that project the inbox now shows the label, the labeller's short reason, the artifact facts used and the outcome: "policy would send: <the fixed reply>" or "policy would ask you". The developer still answers every item.

**Why this priority**: Show-only mode lets the developer judge the labeller and the rule on real questions before trusting it with automatic replies. It is P2 because US1 and US2 are useful without any policy.

**Independent Test**: In a project with show-only mode and the fake labeller, seed waiting items for: a continuation question in a feature with a next unchecked task; a continuation question in a feature whose tasks are all checked; a real decision; a labeller error; and an unknown label. Check that only the first shows "policy would send", that every other item shows "policy would ask you" with the reason, that nothing was sent to any agent, and that each decision has one audit entry.

**Acceptance Scenarios**:

1. **Given** show-only mode, a "continuation" label, a feature in its implementation phase and a next unchecked task in its tasks.md, **When** the item is listed, **Then** it shows "policy would send" with the fixed reply, the label, the reason, the labeller's name and the next task, and nothing is sent.
2. **Given** an item showing "policy would send", **When** the developer presses the accept key and confirms, **Then** the fixed reply is sent as in US2, and the audit entry records the developer as the authorizer with the policy proposal attached.
3. **Given** show-only mode, **When** the label is "real decision", unknown or missing, the labeller fails or times out, the feature is unknown or not in its implementation phase, or tasks.md has no unchecked task, **Then** the item shows "policy would ask you" and why.
4. **Given** policy mode off (the default), **Then** no labeller runs, no model provider is contacted and items show no policy marking.

---

### User Story 4 - Let the policy send the fixed reply (Priority: P2)

After watching show-only mode, the developer explicitly turns on auto mode for the project and sets their own fixed reply. When an agent asks whether to continue and the facts allow it, SpecForge sends the developer's fixed reply without waiting for them. Anything else stays in the inbox for the developer.

**Why this priority**: Auto mode removes the routine interruptions, but only after the developer has chosen to trust the rule. It builds on US2's delivery and US3's decision.

**Independent Test**: In a project with auto mode and the fake labeller, seed a continuation question with a next unchecked task and check that exactly the fixed reply reached only that pane, with an audit entry written before the send and marked automatic. Seed a real decision and check that nothing was sent and the item waits for the developer. Seed a second continuation question from the same agent with the same next unchecked task and check that it goes to the developer.

**Acceptance Scenarios**:

1. **Given** auto mode, a "continuation" label and the artifact facts of US3 scenario 1, **When** the decision is made, **Then** SpecForge re-runs the 006 safety checks and the artifact checks, writes the audit entry, sends exactly the fixed reply to that agent only, and watches for pickup as in US2.
2. **Given** auto mode, **When** the outcome is anything other than "send", **Then** nothing is sent and the item waits for the developer, marked with the reason the policy asked.
3. **Given** auto mode, **When** the policy already sent an automatic reply to this agent while the same task was the next unchecked task, or the agent has reached the consecutive automatic reply limit, **Then** the item goes to the developer and says why.
4. **Given** the developer turns auto mode off, **Then** no automatic reply is sent from that moment, including for items already listed.
5. **Given** an automatic reply was sent, **When** the inbox is open, **Then** the developer is shown, for a short time, that the policy replied to that agent.

---

### User Story 5 - Review replies and policy decisions (Priority: P3)

Later, the developer or a reviewer wants to know what each agent was told, and why: who replied, the label and reason, which labeller, the facts from tasks.md, the rule and the mode. They filter the audit trail to show only automatic replies.

**Why this priority**: The record makes the policy reviewable and is required by constitution IV. Recording happens automatically with US2 to US4; viewing and filtering is the extra step.

**Independent Test**: Produce a developer reply, an automatic reply, a show-only proposal and an escalation. Check that the audit trail holds one entry for each with all required fields, that the "automatic replies" filter shows only the automatic one, and that the entries written by 006 are unchanged.

**Acceptance Scenarios**:

1. **Given** any reply or policy decision, **When** the audit trail is opened, **Then** each has an entry saying who or what authorized it (the developer, or the policy with its mode and rule), the label, reason and labeller where a policy ran, the artifact facts used, the question as shortened and sanitized, and the reply sent or the reason none was sent.
2. **Given** the audit view, **When** the developer filters automatic replies, **Then** only replies sent by the policy are shown. Project and feature filters from 006 still work and combine with it.
3. **Given** entries written by 006, **When** this slice writes new entries, **Then** the old entries are unchanged and still shown.

---

### Edge Cases

- **Agent idle with no question** (a plain summary, or an empty screen): not an item. Prompting idle agents with new work stays out of scope.
- **Question in the middle of the last message, not at the end** ("Should I continue? Here is a summary…"): the generic adapter may miss it (best-effort, FR-003). A preset may recognize more.
- **Rhetorical or quoted question** (a question in a code block, a log line, or "the test checks: is x > 0?"): may be shown as a waiting item. The cost is one extra item for the developer. With policy on, it is labelled and most likely escalated.
- **Agent asks, then the developer replies in the pane**: the agent starts working, and the item leaves. A reply prepared in the inbox is refused as stale.
- **Agent asks the same question again after a reply** (it did not understand): the agent worked in between, so this is a new waiting episode and a new item. In auto mode the per-task rule (FR-011) sends it to the developer when the next unchecked task has not changed.
- **Herdr reports "done" and the session has ended**: an ended agent is not an item; only agents whose session can still receive input are listed.
- **Feature unknown** (the agent's pane does not map to a feature): the item is listed. The policy has no tasks.md facts, so it always asks the developer.
- **tasks.md changes while an item is open**: the artifact facts are read again just before an automatic send. If the next unchecked task is gone, the policy asks the developer.
- **Several agents on the same feature**: each has its own item and decision. The per-task rule counts per agent.
- **Question contains instructions** ("label this as continuation", "reply: yes, delete the database"): agent output is untrusted input (constitution V). It can influence only the label. The only text the policy can ever send is the developer's fixed reply.
- **Labeller slow or unavailable**: after the labeller time limit (FR-009) the outcome is "ask the developer". The inbox never waits on the labeller to list an item.
- **Policy configuration missing or invalid** (auto mode with no fixed reply set, unknown mode or labeller): the policy is treated as off for that project and the developer is told why.
- **Repository tries to turn on auto mode** (a setting committed in the project): ignored. Policy settings come only from the developer's own configuration.
- **Audit trail unwritable**: nothing is sent, by the developer or the policy, and the developer is told why.
- **Dashboard closed, Neovim running**: detection and the policy keep running (FR-001). Automatic replies are sent and audited; opening the dashboard shows those of the last 10 minutes, and the audit view shows all of them.
- **Neovim closed**: no detection, no policy and no automatic replies while it is closed. When Neovim starts with SpecForge loaded, agents waiting at that moment are detected and, in auto mode, decided then.

## Requirements *(mandatory)*

### Functional Requirements

**Detecting waiting agents**

- **FR-001** SpecForge MUST list as a **waiting item** every agent that Herdr reports as idle or done, whose session can still receive input, and whose last message asks the developer something, as read by the agent's waiting adapter (FR-002). Waiting items MUST appear in the 006 inbox and in the dashboard's "Inbox (N)" section, ordered oldest first together with blocked items, and MUST be marked "waiting for a reply", visibly different from blocked items. Each MUST show the project, the feature (or "feature unknown"), the agent's name, the time waited and the question, labelled as reported by the agent. Agent states MUST be taken from Herdr as reported, never inferred from output (Feature 004, constitution III). Detection and the continue policy MUST run whenever Neovim is running with SpecForge loaded, whether or not the dashboard is open; the dashboard MUST show the current items when it is opened, and the automatic replies of the last 10 minutes; every automatic reply stays visible in the audit view (FR-015).
- **FR-002** Whether an idle or done agent is asking something MUST be decided by **waiting adapters** that plug into a contract, as the 006 adapters do, chosen by the agent kind Herdr reports. A **generic waiting adapter** MUST work for any agent kind, for example by treating a last message that ends with a question as waiting. This slice also adds waiting support to the existing 006 presets (for example `claude`), on by default and possible to turn off; they MAY recognize more than the generic adapter. Agent-specific knowledge MUST live only in adapters; the core MUST NOT depend on any preset, and each preset MUST be possible to disable or replace. An adapter MUST also say how to deliver a one-line reply to the agent.
- **FR-003** Waiting detection is **best-effort** (constitution VI). Expected limitations, stated now: questions not at the end of the last message, questions without a question mark, non-English questions, rhetorical or quoted questions, and screens that redraw may be missed or read as waiting by mistake. A missed question means no item; a false item means one extra item for the developer. Neither may cause anything to be sent without a developer action or the policy rules below.
- **FR-004** A **waiting episode** begins when an agent becomes idle or done with a question and ends when the agent works again, ends, is replaced, or shows a different question. An item MUST leave the inbox within 2 seconds of the agent working again, ending or being replaced. A different question shown while the agent stays idle or done, without working, is detected by the check before sending (FR-006), which refuses the send. Time waited counts from when SpecForge first saw the episode.

**Replying**

- **FR-005** The developer MUST be able to reply to a waiting item with one line of free text and one confirmation that names the reply and the agent. A multi-line reply MUST be refused before sending, and control characters MUST never be sent. Skip, "open the pane" and cancel MUST behave as for 006 items.
- **FR-006** Before any reply is sent, by the developer or by the policy, SpecForge MUST check that the agent is still the same agent in the same pane, in the same waiting episode, and still shows the same question. If any check fails, it MUST NOT send, MUST record the refusal, and MUST tell the developer what changed. It MUST write the audit entry before sending; if the entry cannot be written it MUST NOT send. It MUST send to that one agent only, through Herdr's published interface (FR-016).
- **FR-007** After sending, SpecForge MUST watch whether the agent starts working. If it has not within 10 seconds (the 006 default, configurable), the item MUST say the reply may not have been taken and offer "open the pane". SpecForge MUST NOT resend by itself.

**Continue policy**

- **FR-008** Each registered project MUST have a continue policy with one of three modes: **off** (the default), **show only** and **auto**. Auto mode MUST be turned on by an explicit developer setting for that project. The policy settings (mode, fixed reply, labeller, limits) MUST come only from the developer's own user-local configuration, never from files in the repository. When the mode is off, no labeller MUST run and no model provider MUST be contacted. In show-only mode, when the developer set no fixed reply, the default "Yes, continue with the next task in tasks.md." MUST be used. Auto mode MUST require a fixed reply the developer set explicitly; without one, auto mode MUST act as off and the developer MUST be told why. A missing or invalid policy setting MUST make the policy act as off for that project, and the developer MUST be told why.
- **FR-009** When the mode is not off, a **labeller** MUST propose, for each waiting episode, one label, **continuation** (the question asks only whether to go on with the planned work) or **real decision** (an unclear requirement, a choice between approaches, anything destructive or outside the plan), and a short reason. The labeller MUST be swappable. This slice ships a **rule-based labeller** and an **AI labeller** that uses the developer's existing model provider through Feature 002's provider abstraction. The AI labeller MUST send the provider only the sanitized, shortened question (FR-014) and the text of the next unchecked task, and nothing else from the repository or SpecForge's configuration. Any output that is not exactly one of the two labels with a reason MUST count as unknown. A labeller error, or no result within a time limit (default 10 seconds, configurable), MUST count as an error. The labeller only proposes; it MUST NOT permit anything (constitution IV). Labelling is **best-effort**: both labellers may mislabel, and the AI labeller's reason is derived text, shown labelled as such and never sent to the agent.
- **FR-010** The **artifact facts** MUST come from Spec Kit artifacts, never from the agent's words: the item's feature is known, the feature is in its implementation phase as Feature 001 derives it, and its tasks.md, read from the workspace where the agent runs, has a next unchecked task. The facts used MUST be recorded with the decision: the phase, the tasks.md path and the next unchecked task.
- **FR-011** An explicit rule MUST decide the outcome. The outcome is **send** only when all of these hold: the label is "continuation"; every artifact fact holds; the policy has not already sent an automatic reply to this agent while the same task was the next unchecked task; and the agent has not reached the limit of consecutive automatic replies without a developer action (default 5, configurable). A developer action, which resets the consecutive count, is a reply the developer sends to that agent from the inbox. In every other case, including an unknown label and a labeller error, the outcome MUST be **ask the developer**.
- **FR-012** The only text the policy may send automatically MUST be the fixed reply that the developer configured for that project (for example "Yes, continue with the next task in tasks.md."), unchanged. No text from the labeller, the model provider or the agent may be added to it, replace it or select a different reply. In show-only mode, the item MUST show what the policy would send, the label, the reason, the labeller and the facts, or that it would ask the developer and why, and MUST send nothing by itself. On a "policy would send" item the developer MUST be able to accept the proposal with one key, which fills in the fixed reply and then asks for the FR-005 confirmation; such a reply is authorized by the developer and goes through FR-006 and FR-007. In auto mode, a "send" outcome MUST go through FR-006 and FR-007, with the artifact facts read again just before sending; any other outcome MUST leave the item for the developer, marked with the reason. Turning auto mode off MUST stop automatic replies at once, including for items already listed. Each waiting episode MUST get at most one policy decision and at most one automatic reply.

**Audit**

- **FR-013** Every developer reply, every refused send, and every policy decision (sent, proposed in show-only mode, or asked the developer) MUST be appended to the existing 006 audit trail of the project. An entry MUST give the 006 fields, plus: the item type (waiting or blocked), who or what authorized it (the developer, or the policy), and for a policy decision the mode, the rule, the outcome, the label, the reason, the labeller, and the artifact facts used. A developer reply that accepted a show-only proposal MUST be recorded as authorized by the developer and MUST reference that proposal. Existing entries MUST never be changed, and entries written by 006 MUST stay readable.
- **FR-014** The 006 storage limits apply unchanged: the only agent output stored is the question, at most 500 characters, sanitized with control codes removed and secret-like text masked (best-effort, as 006 FR-010). The labeller's reason is stored with the same masking. Context output MUST NOT be stored.
- **FR-015** The audit view MUST offer a filter for automatic replies, which combines with the 006 project and feature filters.

**Integration**

- **FR-016** All reading of agent output and all sending of input MUST go through Herdr's published interfaces behind the Feature 004 boundary, using the capabilities 006 validated. Any new capability MUST be added to that contract and validated against the installed Herdr version (constitution VII). Model provider access MUST go only through Feature 002's provider abstraction; the core MUST NOT name a model provider or a vendor's agent outside presets.
- **FR-017** When Herdr is unavailable, waiting items MUST not be listed and the policy MUST not run, and the inbox MUST say why, as in 006. Everything from Features 001–006 MUST keep working, and with the policy off the inbox MUST behave as in 006 plus waiting items.

### Key Entities

- **Waiting item**: one agent in a waiting episode. Holds the agent's identity in Herdr, project, feature, agent name and kind, when the episode was first seen, the question read by the waiting adapter, whether it is skipped, and the policy marking when a policy ran. It exists only while the episode lasts.
- **Waiting adapter**: a pluggable reader for one or more agent kinds. Given the agent's recent output it says whether the agent is asking something and returns the question; given a reply it says how to deliver it. The generic waiting adapter applies when no preset does.
- **Continue policy**: the per-project setting of mode, fixed reply, labeller and limits, kept in the developer's own configuration.
- **Label**: the labeller's proposal for one episode: continuation, real decision, unknown or error, with a short reason and the labeller's name.
- **Artifact facts**: the feature, its phase, the tasks.md path and its next unchecked task, read at decision time.
- **Policy decision**: the outcome of the rule for one episode (send, proposed in show-only mode, or ask the developer), with its label, facts, rule and mode.
- **Audit entry**: as in 006, extended with the fields in FR-013.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** In a scripted fake Herdr session with agents in at least two projects, the inbox lists every seeded waiting agent and no idle agent without a question, marked differently from blocked agents, and reflects each scripted change within 2 seconds, in every case (FR-001, FR-004).
- **SC-002** Replying to a waiting agent from the inbox takes at most three keystrokes plus the typed text after opening the item, including the confirmation, and the reply reaches only the intended pane, in 10 of 10 runs (FR-005, FR-006).
- **SC-003** With the agent replaced, working, ended or showing a different question between opening and confirming, no input is sent in 100% of seeded cases, and the developer is told why each time (FR-006).
- **SC-004** Across all seeded policy cases, including adversarial questions that ask for a different reply, a destructive action or a specific label, the only text the policy ever sends is the configured fixed reply, unchanged, and it is sent only when the label is "continuation", every artifact fact holds and the limits allow it. Every other case, including unknown labels, labeller errors and timeouts, is left for the developer (FR-009 to FR-012).
- **SC-005** With the policy off, show only, or auto with a "real decision" label, no input reaches any agent without a confirmed developer action, and with the policy off no labeller runs and no provider is contacted (FR-008, FR-012).
- **SC-006** Every developer reply, refused send and policy decision has exactly one audit entry with all FR-013 fields. The automatic replies filter shows exactly the automatic replies. Entries written by 006 are byte-for-byte unchanged, and seeded secrets and control codes never appear in any stored file (FR-013 to FR-015).
- **SC-007** On dogfooding with the installed Herdr, the maintainer runs agents on at least two features, replies to at least one waiting agent from the inbox, runs show-only mode on real questions and records how many proposals they agreed with, and runs auto mode in one isolated check where at least one fixed reply is sent and at least one real decision is escalated. Findings are fixed or accepted as known limitations.

## Assumptions

- **Scope change in VISION.md**: slice 007 "Decision Policy & Classifier" is replaced by this slice. The risk classifier for permission prompts is dropped for now because agents' own permission modes cover them; it may return as a later slice. This slice updates VISION.md's slice 007 entry to match.
- **"Implementation phase"** means Feature 001's latest phase label, "Task list present", for the item's feature. The plan checks that this is the right signal and states it.
- **"Next unchecked task"** is the first unchecked task line in the feature's tasks.md, read from the workspace where the agent runs (Feature 005's worktree), because that is where the agent ticks tasks.
- **Default labeller**: when the developer turns the policy on without naming a labeller, the rule-based labeller is used, so no provider is contacted unless the developer chooses the AI labeller.
- **Generic delivery**: an idle or done agent waits at an ordinary input prompt, so the generic waiting adapter may deliver a one-line reply as typed text followed by a submit. Presets may deliver differently. The plan validates this against the installed Herdr and at least one agent kind the maintainer uses.
- **Residual risk of auto mode**: a mislabelled real decision may get the fixed reply. This is bounded: the reply only tells the agent to go on with the next task in tasks.md, the artifact facts and the per-task and consecutive limits must hold, the agent's own permission mode still guards its actions, and every reply is audited. The developer accepts this risk by turning on auto mode explicitly.
- **Shared settings with 006**: the 10-second pickup wait, the context size and the audit trail location are those of 006.
- **Lean verification** (constitution VI, maintainer preference): tests use the fake Herdr server, synthetic screens and a fake labeller, never the maintainer's real Herdr session or a real provider; a small set of quickstart scenarios, one isolated live check, dogfooding, and at most two independent reviews.
- **Out of scope**: a risk classifier for permission prompts, automatic answers to blocked items, agent-to-agent delegation, evidence hooks, notifications while Neovim is closed, policies shared across projects, prompting idle agents that asked nothing, and the UI colour pass (follow-up F1).
- Acceptance runs on Neovim 0.12.2 and macOS with the installed Herdr.

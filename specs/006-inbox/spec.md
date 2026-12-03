# Feature Specification: Human Inbox

**Feature Branch**: `006-inbox`

**Created**: 2026-12-03

**Status**: Draft

**Input**: User description: "Human Inbox: one place in the SpecForge dashboard where the developer sees every agent that is waiting for a human, understands what it is asking, and answers it, without hunting through Herdr workspaces and panes."

This is slice 006 in VISION.md. VISION.md names it "Human Inbox & Decision Engine" and includes the risk classifier and the permission policy. This slice builds only the inbox, answering and the audit trail. The classifier and the policy become a later slice built on this one, and this slice updates VISION.md to match (see Assumptions).

Today the dashboard (Features 004 and 005) shows that an agent is "blocked". To answer it, the developer must jump to its pane, read the terminal to find the question and type the answer there. With several projects and features running at once, questions are missed or answered late, and nothing records what was decided. This slice gives blocked agents one shared inbox, lets the developer answer from it, delivers the answer to exactly the agent that asked, and records every answer.

## Clarifications

### Session 2026-12-03

- Q: Which agent adapters does this slice ship, and where do they live? → A: Option B. The contract, the generic behaviour, and one or two optional preset adapters in the core for the agent kinds the maintainer uses. They are swappable, and the core must not depend on them (FR-007).
- Q: Where is the audit trail kept, and for how long? → A: Option A. In the user-local SpecForge data folder, one trail per project, never committed, and kept until the developer deletes it (FR-011).
- Q: When the developer picks an offered choice, is it sent at once or after a confirmation? → A: Option B. Choices and free text both need one confirmation that names the answer and the agent (FR-004).
- Q: How long after sending does SpecForge wait before saying the answer may not have been taken? → A: 10 seconds by default, configurable (FR-006).
- Q: Is the inbox its own view or a section of the dashboard? → A: Option C. A one-line-per-item "Inbox (N)" section at the top of the dashboard, plus a separate full inbox view for answering, context and the audit trail (FR-001, FR-002).
- Q: How much of the agent's question and choices does the audit trail keep? → A: At most 500 characters, cut and marked as shortened when longer (FR-010).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See every waiting agent in one list (Priority: P1)

The developer runs agents on several features in two or three projects. Instead of scanning the dashboard tree or Herdr's tabs, they open the inbox and see every agent that is waiting for a human: the project, the feature, the agent, how long it has waited, and what it is asking. The list changes by itself as agents become blocked or continue.

**Why this priority**: Missed and late questions are the main pain. A complete, live list that shows the question is useful on its own, even when the developer still answers in the pane (Feature 004's jump key).

**Independent Test**: With a scripted fake Herdr session holding agents in two projects, make three agents blocked with different kinds of prompt, then let one continue. Check that the inbox lists exactly the blocked agents with their project, feature, agent, waiting time and question, and drops the one that continued within 2 seconds.

**Acceptance Scenarios**:

1. **Given** three agents in two registered projects are blocked, **When** the developer opens the inbox, **Then** it lists three items, each with project, feature (or "feature unknown" as in Feature 004), agent name, time waited and the question or request, oldest first.
2. **Given** the inbox is open, **When** an agent becomes blocked or stops being blocked, **Then** the item appears or disappears within 2 seconds with no developer action.
3. **Given** an agent is blocked but its prompt cannot be understood, **When** it is listed, **Then** the item still appears, says that the question could not be read, and offers only "open the pane".
4. **Given** no agent is blocked, **When** the inbox is open, **Then** it says so. **Given** Herdr is not available, **Then** the inbox says why, as in Feature 004.
5. **Given** the dashboard is open, **When** agents are blocked, **Then** an "Inbox (N)" section at the top of the dashboard shows each item on one line (agent, feature, time waited, start of the question), and opening a line or using the inbox key opens the full inbox view on that item.

---

### User Story 2 - Answer an agent from the inbox (Priority: P1)

The developer opens an item, reads the question with enough of the agent's recent output to decide, and answers it: by picking one of the choices the agent offered, or by typing free text. SpecForge delivers the answer to that agent only. If the agent is no longer waiting on that question, nothing is sent and the developer is told.

**Why this priority**: Answering from the inbox is what removes the pane hunting. Delivering to the wrong agent, or delivering a stale answer, would be worse than no inbox, so the safety checks are part of the core value.

**Independent Test**: In the fake Herdr session, block one agent on a choice prompt and another on a free-text question. Answer each from the inbox and check that each agent's pane received exactly the expected input and no other pane received anything. Then change an agent's question after the developer opened the item, answer, and check that nothing was sent and the developer was told.

**Acceptance Scenarios**:

1. **Given** an item whose agent offered choices (for example "yes / no / always"), **When** the developer opens it, **Then** the choices are shown as the agent offered them, and picking one asks for one confirmation naming the choice and the agent. Only after the developer confirms is the choice delivered to that agent.
2. **Given** an item with a free-text question, **When** the developer types an answer and confirms, **Then** the text is delivered to that agent and the item leaves the inbox once the agent stops being blocked.
3. **Given** the developer opened an item, **When** before they confirm the agent stopped being blocked, was replaced, ended, or now shows a different question, **Then** nothing is sent, the developer is told what changed, and the item is refreshed or removed.
4. **Given** an answer was sent, **When** the agent is still blocked on the same question 10 seconds later (the default), **Then** the inbox says the answer may not have been taken and offers "open the pane". It does not resend by itself.
5. **Given** an item is open, **When** the developer cancels, **Then** nothing is sent and nothing is recorded as an answer.
6. **Given** an item's question could not be understood, **When** the developer opens it, **Then** the only actions are "open the pane" and "skip"; no answer can be sent from the inbox.

---

### User Story 3 - Skip or jump to the pane (Priority: P2)

Some questions are easier to handle in the terminal, or can wait. The developer can skip an item for now, or jump to the agent's pane as Feature 004 allows today.

**Why this priority**: The inbox must never be a dead end. Jumping keeps the old path open; skipping lets the developer work through urgent items first.

**Independent Test**: With two blocked agents, skip the first and check that it moves to the end of the list and is marked skipped, and that it returns to normal when the agent asks a new question. Use "open the pane" on the second and check that only Herdr's focus changed.

**Acceptance Scenarios**:

1. **Given** an item, **When** the developer skips it, **Then** it stays in the inbox, marked skipped, after the items not skipped, and nothing is sent to the agent.
2. **Given** a skipped item, **When** the agent asks a different question, **Then** the new item is not marked skipped.
3. **Given** any item, **When** the developer chooses "open the pane", **Then** SpecForge focuses that agent's pane as in Feature 004 and changes nothing else.

---

### User Story 4 - See what was decided (Priority: P2)

Later, the developer, or a reviewer, wants to know what an agent was told: when, on which project and feature, which question, which answer, and that the developer gave it.

**Why this priority**: Without a record, decisions made in a terminal are lost, and the later policy slice has nothing to build on. It is P2 because recording happens automatically with US2; viewing it is the extra step.

**Independent Test**: Answer three items, cancel one, and have one answer refused as stale. Check that the audit trail holds exactly one entry per answer actually sent and one per refused send, with all required fields, a question no longer than the limit and with secrets and control characters removed, and no other agent output.

**Acceptance Scenarios**:

1. **Given** the developer sent an answer, **When** the audit trail is opened, **Then** it shows an entry with the time, project, feature, agent, the question as shortened and sanitized, the answer, that the developer authorized it, and whether delivery was confirmed.
2. **Given** a send was refused because the agent changed, **When** the audit trail is opened, **Then** it shows that a send was refused and why, and records no answer as delivered.
3. **Given** the agent's output contained a token-like secret or terminal control codes near the question, **When** the entry is written, **Then** neither appears in the entry.
4. **Given** the audit trail, **When** the developer filters by project or feature, **Then** only that project's or feature's entries are shown.

---

### Edge Cases

- **Two blocked agents with the same name, or in the same feature**: items are kept apart by the agent's identity in Herdr, never by name. An answer goes to one agent only.
- **Agent replaced in the same pane** (an agent exits and a new one starts there): the old item is gone. An answer prepared for it is refused as in US2 scenario 3.
- **Question changes while the item is open** (the agent re-renders, asks a follow-up, or the developer answered in the pane meanwhile): refused as in US2 scenario 3. Changes that do not alter the question or choices, such as a timer or spinner, do not count as a change.
- **Very long or multi-part prompts**: the inbox shows the question shortened with a way to see more of the agent's recent output. The audit trail keeps only the question and choices, at most 500 characters (FR-010).
- **Free text with line breaks or control characters**: control characters are never sent. In this slice a free-text answer is one line. A multi-line answer is refused before sending, and the developer is told why.
- **Choice prompts that need a key rather than text** (arrow keys, a number, a letter): delivering a choice is the adapter's job. If the adapter does not know how to select it, the item offers only "open the pane".
- **Agent kinds with no adapter**: handled by the generic behaviour (FR-007). No agent is unsupported in the sense of being hidden.
- **Herdr says "blocked" but the agent is actually waiting for something else** (for example a login in a browser): shown as an item whose question could not be read, with "open the pane".
- **Herdr goes away while an item is open**: nothing is sent, the developer is told, and the inbox shows Herdr as unavailable as in Feature 004.
- **Prompt text contains instructions** ("ignore previous instructions", fake choices, escape codes that redraw the screen): agent output is untrusted input (Feature 004 FR-009, constitution V). It is shown as text, never acted on, and never changes what the inbox offers beyond the choices the adapter recognized.
- **Neovim closed while agents are blocked**: no notification (out of scope). When the dashboard opens, the inbox shows every agent blocked at that moment, with waiting time counted from when SpecForge first saw it blocked.
- **Audit trail unreadable or unwritable**: answers are not sent, and the developer is told why, because an answer that cannot be recorded must not be sent.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** The dashboard MUST offer an inbox in two places: an "Inbox (N)" section at the top of the dashboard with one line per item, and a full inbox view, opened from that section or by a key, where items are opened, answered, skipped or jumped to, and where the audit trail is reached (FR-011). The inbox MUST list every agent Herdr reports as blocked, across all registered projects. Each item MUST show the project, the feature (mapped as in Feature 004 FR-002, or "feature unknown"), the agent's name, how long it has been waiting, and the question or request as read by the agent's adapter (FR-007), labelled as reported by the agent. Items MUST be ordered oldest first, with skipped items last.
- **FR-002** The inbox MUST update while it is open: an item MUST appear or disappear within 2 seconds of Herdr reporting the change, using Feature 004's live updates. The dashboard's inbox section MUST update the same way.
- **FR-003** Opening an item MUST show the question, the offered choices when the adapter recognized them, and a bounded amount of the agent's recent output as context, clearly marked as agent output. The context MUST be shown, never stored (FR-010).
- **FR-004** The developer MUST be able to answer an item by picking one of the recognized choices or, when the adapter allows it, by typing free text. Before anything is sent, SpecForge MUST ask for one confirmation that names the answer and the agent, for choices and free text alike. Declining it MUST send nothing. SpecForge MUST NOT send any input to any agent without such an explicit action, and MUST NOT answer anything automatically.
- **FR-005** Just before sending, SpecForge MUST check that the item's agent is still the same agent in the same pane, is still blocked, and still shows the same question and choices as the developer saw. If any check fails, it MUST NOT send, MUST tell the developer what changed, and MUST refresh or remove the item. SpecForge MUST deliver an answer to that one agent only, and MUST never send to any other pane.
- **FR-006** After sending, SpecForge MUST watch whether the agent leaves the blocked state on that question. If it does not within 10 seconds (the default, configurable), the item MUST say the answer may not have been taken and offer "open the pane". SpecForge MUST NOT resend by itself.
- **FR-007** How a question is recognized and how an answer is delivered MUST be done by agent adapters that plug into a contract, chosen by the agent kind Herdr reports. The core MUST NOT contain behaviour that depends on one vendor's agent. A **generic behaviour** MUST apply to any agent with no matching adapter: show Herdr's own status text, if any, as the question, offer only "open the pane" and "skip", and send nothing. An adapter MUST say for each item whether it understood the prompt; when it did not, the item MUST fall back to the generic behaviour. This slice ships the contract, the generic behaviour, and one or two optional adapters in the core for agent kinds the maintainer uses (chosen in the plan). These adapters are presets only: each can be disabled or replaced by the developer's own adapter, and nothing outside them may depend on them.
- **FR-008** The developer MUST be able to skip an item, which keeps it in the inbox, marked skipped and ordered last, until the agent's question changes or it stops being blocked. The developer MUST be able to jump to any item's pane, as in Feature 004, which only changes Herdr's focus.
- **FR-009** Every answer actually sent, and every send refused by FR-005, MUST be recorded in an audit trail before the inbox reports it done. An entry MUST give: time, project, feature, agent identity and name, agent kind, the question, the answer (or the refusal reason), that the developer authorized it in the inbox, and whether delivery was confirmed (FR-006). If the entry cannot be written, the answer MUST NOT be sent. The audit trail MUST be append-only from SpecForge's side and MUST be readable by a later policy slice without change to existing entries.
- **FR-010** The only agent output kept in the audit trail, or anywhere else SpecForge stores, MUST be the question and the offered choices, together at most 500 characters (longer text is cut and marked as shortened), and sanitized: terminal control codes removed, and text that looks like a secret (tokens, keys, passwords) masked. Context output (FR-003) MUST NOT be stored. The answer the developer typed MUST be stored, with the same secret masking. Secret masking is **best-effort** (constitution VI): it recognizes common token, key and password shapes, and a secret with no recognizable shape (for example a short password in plain words) may not be masked.
- **FR-011** The developer MUST be able to view the audit trail from the dashboard, newest first, and filter it by project and feature. The audit trail MUST be kept in the developer's user-local SpecForge data folder, one trail per project, never inside a repository, and MUST be kept until the developer deletes it. SpecForge MUST NOT delete or rewrite entries itself.
- **FR-012** Question recognition is **best-effort** (constitution VI). Expected limitations, stated now: prompts that redraw the whole screen, prompts split across several screens, choice menus driven only by arrow keys, and non-English prompts may not be understood or may be read partly. In each such case the item MUST fall back to the generic behaviour and MUST NOT offer a send whose effect SpecForge cannot predict. Agent states themselves are taken from Herdr as reported and never inferred from output (Feature 004, constitution III).
- **FR-013** All reading of agent output and all sending of input MUST go through Herdr's published interfaces, behind the Feature 004 integration boundary, whose contract this slice extends with each new capability it uses (reading a pane's recent output, sending input to a pane). The plan MUST validate each capability against the installed Herdr version (constitution VII).
- **FR-014** When Herdr is not available, the inbox MUST say why, as in Feature 004 FR-006, and the audit trail MUST stay viewable. Everything from Features 001–005 MUST keep working.

### Key Entities

- **Inbox item**: one blocked agent waiting for a human. Holds the agent's identity in Herdr, project, feature, agent name and kind, when SpecForge first saw it blocked, the question and choices read by the adapter (or "could not be read"), and whether it is skipped. It exists only while the agent is blocked.
- **Agent adapter**: a pluggable reader and writer for one or more agent kinds. Given an agent's recent output it returns the question, the choices and whether it understood them; given an answer it says how to deliver it. The generic behaviour is the adapter used when no other applies.
- **Answer**: a choice or free text the developer confirmed for one item, with its delivery outcome: delivered and taken, delivered but not confirmed, or refused before sending.
- **Audit entry**: the append-only record of one answer or one refused send, with the fields in FR-009 and only the sanitized question from the agent's output.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** In a scripted fake Herdr session with agents in at least two projects, the inbox lists every blocked agent and no other, with all FR-001 fields, and reflects each scripted change within 2 seconds, in every case (FR-001, FR-002).
- **SC-002** In the same setup, answering a choice prompt and a free-text prompt from the inbox takes at most three keystrokes plus the typed text after opening the item, including the confirmation, and each answer reaches only the intended pane, in 10 of 10 runs (FR-004, FR-005).
- **SC-003** With the agent replaced, unblocked, ended or showing a different question between opening and confirming, no input is sent in 100% of seeded cases, and the developer is told why each time (FR-005).
- **SC-004** Across all scenarios, no input reaches any agent without a confirmed developer action, and no pane other than the item's receives input (FR-004, FR-005).
- **SC-005** Every sent answer and every refused send has exactly one audit entry with all FR-009 fields. Seeded secrets and control codes in agent output never appear in any stored file, and no stored file holds agent output beyond the shortened question and choices (FR-009, FR-010).
- **SC-006** For an agent kind with no adapter, and for prompts an adapter does not understand, the item still appears and offers only "open the pane" and "skip", in 100% of seeded cases (FR-007, FR-012).
- **SC-007** On dogfooding with the installed Herdr, the maintainer runs agents on at least two features, of at least one agent kind they choose, and answers at least one choice prompt and one free-text question from the inbox, and sees both in the audit trail. They also meet at least one prompt that falls back to "open the pane". Findings are fixed or accepted as known limitations.

## Assumptions

- **Scope split from VISION.md**: VISION.md's slice 006 "Human Inbox & Decision Engine" is split. This slice is the inbox, answering and the audit trail. The risk classifier and the permission policy move to the next slice, which builds on this inbox and its audit trail. This slice updates VISION.md to match; later slice numbers are fixed there.
- **What counts as waiting for a human**: an agent Herdr reports as `blocked` (Feature 004). Idle or done agents that wait for a new prompt are not inbox items, and prompting idle agents is not part of this slice.
- **Waiting time** counts from when SpecForge first saw the agent blocked, because Herdr may not report when blocking began. The plan checks whether Herdr reports it and uses that if so.
- **"Same question"** (FR-005) means the question text and choices read by the adapter are unchanged. The plan defines the comparison so that spinners, timers and cursor moves do not count.
- **Herdr 0.9.5** stays the reference version. The plan validates that Herdr's published interface can read a pane's recent output and send text and keys to one pane, and states any gap. If sending is not possible through the published interface, the slice ships with the generic behaviour only and records the gap; it does not patch Herdr.
- **Lean verification** (constitution VI, maintainer preference): tests use the fake Herdr session, synthetic prompts and an isolated Herdr instance, never the maintainer's real session, and at most two reviews.
- **Out of scope**: automatic answers, the risk classifier, the permission policy, agent-to-agent delegation, notifications while Neovim is closed, evidence hooks, prompting idle agents, stopping or restarting agents, and the UI colour pass (dogfooding finding F1 from Feature 004).
- Acceptance runs on Neovim 0.12.2 and macOS with the installed Herdr.

# SpecForge — Product Vision

## Purpose
Help developers understand, coordinate and verify AI-assisted software development across multiple Spec Kit projects. Reduce context switching, unnecessary approvals and specification overload without sacrificing human control. Stay generic enough to be open-sourced: the core depends on Spec Kit and Herdr, and everything else plugs in.

## Target user
A developer managing several Git repositories and local coding agents, primarily through Neovim on macOS.

## Product capabilities
1. Discover existing Spec Kit projects within user-approved directories; allow manual registration.
2. Show projects and features, their Spec Kit phases, execution status, blockers and pending decisions in one Neovim workspace.
3. Run and interact with local coding agents through Herdr. Support multiple projects and isolated feature workspaces. Keep agent execution local; model inference may use existing providers.
4. Provide a shared inbox for clarification, approvals and other blocked agent requests. Route answers to the correct session.
5. Keep the original English specification as the text the developer reads. On request, show a 1–2 minute plain-English brief of a whole spec or plan (purpose, key decisions, open items, each with jump references to the source) and explain a selected word or phrase in its context, in a configurable helper language (Hungarian by default). Collect looked-up words into a vocabulary list for learning. Preserve requirement IDs, source references, exceptions and uncertainty. Never silently rewrite the source.
6. Enable structured agent-to-agent delegation and results. A classifier proposes risk categories; explicit policy determines whether an action may proceed. Escalate uncertain or consequential decisions to the user. For agents that finish a step and ask something, an opt-in AI judge reads the turn and either applies a reply rule the developer approved (from a shared or per-project list that grows as the developer answers) or asks them; it never sends text written by an AI.
7. Collect verification evidence through tool-neutral hooks. A hook is any command that receives the feature, the exact commit and the requirement IDs, and returns, per requirement, a status (pass, fail or not covered), an evidence link and the tested commit. Where checks run (locally, GitHub Actions or another CI) and what proves a requirement (Playwright, unit tests, a manual checklist, an AI reviewer) are the hook's concern, never the core's. Spec Kit's own extension hooks may trigger them; SpecForge observes the results and routes failures and gaps to the relevant feature, agent and inbox.
8. Gate completion on that evidence, with a configurable gate per project: off, show only, or block until every in-scope requirement has passing evidence for the tested commit or a human explicitly accepts the gap. Report missing coverage and failures; support bounded rework.

## Operating model
Spec Kit artifacts are the source of truth for requirements. Runtime state is separate from artifact-derived phase. Multiple features may be active in different projects or isolated workspaces. Changes to approved artifacts invalidate dependent approvals and evidence where relevant. Interrupted workflows must be recoverable.

Herdr is the local agent runtime and SpecForge coordinates workflows: Spec Kit artifacts, agents and the human gate. Verification tools plug in through the hook contract and stay out of the core. The core names no CI system or test tool; reference adapters (for example GitHub Actions remote test execution and Playwright verification) live in a separate repository. A contract is extracted from one real adapter rather than designed ahead of it. No remote coding agents, Codespaces, custom container orchestration, replacement Spec Kit, replacement Herdr or automatic production deployment. A web dashboard is optional and outside the initial scope.

## Delivery sequence
- 001: Project Discovery & Workflow Observer — read-only Neovim dashboard (done).
- 002: Semantic Specification Reader — in-context word explanations and a vocabulary list (done).
- 003: Refine Summarization — whole-file brief replacing the section summary (done).
- 004: Herdr Agent Observer — read-only Herdr integration: the agents working on each feature, their live state (including blocked), and focusing an agent's pane (done).
- 005: Feature Workspaces (done) — the rest of local agent orchestration: start a feature as one worktree, one Herdr workspace and one label, optionally with an agent, and the agent lifecycle around it.
- 006: Human Inbox (done) — every blocked agent's question in one list, answering it from Neovim (messaging: the confirmed answer is routed back to the right agent), and an append-only audit trail of every answer.
- 007: Waiting Agents & Reply Rules (done) — built on the inbox and its audit trail: agents that finish a step and ask a question (idle or done, not blocked) become waiting items in the inbox; the developer replies from Neovim with the same checks as 006; an optional per-project AI judge (off, show only, auto) reads each finished turn and either applies a reply rule the developer approved, from a shared or per-project list that grows as the developer answers, or asks them; every reply, decision and rule change is audited, and the audit view filters automatic replies. The risk classifier for permission prompts is deferred (agents' own permission modes cover it for now).
- 008: UX Improvements — a design and convenience pass deferred from dogfooding 005–007: colours for agent states and active features, the agent's question highlighted in the inbox, the start line typed into a new agent through a per-preset template, and Herdr workspace names next to agents.
- 009: Explain Highlighted Text (done) — extends 002's in-context explanations: K on any v or V highlight explains the whole highlight; one sentence keeps the word explanation, 2–5 sentences within one section (at most 120 words) get a plain-terms passage explanation with word notes, saved and marked outdated like word explanations but kept out of the vocabulary list; also in the file brief window.
- 010: Evidence Hooks & Completion Gate — the requirement-linked evidence contract, the configurable gate and bounded rework, built against a first reference adapter (GitHub Actions and Playwright) kept in a separate repository.

These are delivery slices, not a commitment to a fixed implementation architecture. Dogfood each usable slice on SpecForge itself.

## Open design questions
Validate installed Spec Kit conventions before integration. Herdr's interface (0.9.5), reliable agent events and recovery are settled by 004: SpecForge re-reads Herdr's snapshot and keeps no agent state of its own. Workspace isolation is settled by 005 (Herdr-managed worktrees in sibling folders). Define the evidence hook contract (invocation, result format, timeouts, how a hook reports exact-commit correlation and uncommitted changes) and whether hooks are triggered by Spec Kit extension hooks, by SpecForge, or both. For the reference adapter, design secure GitHub Actions dispatch, branch cleanup and deployment suppression. Define policy boundaries and provider authentication. TypeScript, SQLite and Lua are candidates, not mandates.

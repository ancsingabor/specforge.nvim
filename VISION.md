# SpecForge — Product Vision

## Purpose
Help developers understand, coordinate and verify AI-assisted software development across multiple Spec Kit projects. Reduce context switching, unnecessary approvals and specification overload without sacrificing human control.

## Target user
A developer managing several Git repositories and local coding agents, primarily through Neovim on macOS.

## Product capabilities
1. Discover existing Spec Kit projects within user-approved directories; allow manual registration.
2. Show projects and features, their Spec Kit phases, execution status, blockers and pending decisions in one Neovim workspace.
3. Run and interact with local coding agents through Herdr. Support multiple projects and isolated feature workspaces. Keep agent execution local; model inference may use existing providers.
4. Provide a shared inbox for clarification, approvals and other blocked agent requests. Route answers to the correct session.
5. Keep the original English specification as the text the developer reads. On request, show a concise plain-English summary of a section and explain a selected word or phrase in its context, in a configurable helper language (Hungarian by default). Collect looked-up words into a vocabulary list for learning. Preserve requirement IDs, source references, exceptions and uncertainty. Never silently rewrite the source.
6. Enable structured agent-to-agent delegation and results. A classifier proposes risk categories; explicit policy determines whether an action may proceed. Escalate uncertain or consequential decisions to the user.
7. Offload Docker, Supabase database/RLS/auth tests, heavy integration tests and browser tests to GitHub Actions. Keep agents, source editing and lightweight checks local. Return run status, logs and evidence to the relevant feature and agent.
8. Independently verify implementation against approved requirements. Use Playwright for browser behavior and appropriate other tests for non-browser requirements. Link evidence to requirement IDs and tested commit. Report missing coverage and failures; support bounded rework.

## Operating model
Spec Kit artifacts are the source of truth for requirements. Runtime state is separate from artifact-derived phase. Multiple features may be active in different projects or isolated workspaces. Changes to approved artifacts invalidate dependent approvals and evidence where relevant. Interrupted workflows must be recoverable.

Herdr is the local agent runtime, SpecForge coordinates workflows, and GitHub Actions executes heavy tests. No remote coding agents, Codespaces, custom container orchestration, replacement Spec Kit, replacement Herdr or automatic production deployment. A web dashboard is optional and outside the initial scope.

## Delivery sequence
- 001: Project Discovery & Workflow Observer — read-only Neovim dashboard.
- 002: Semantic Specification Reader — source-linked section summaries, in-context word explanations and a vocabulary list.
- 003: Local Agent Orchestration — Herdr integration, lifecycle and messaging.
- 004: Human Inbox & Decision Engine — questions, policy, classifier and audit trail.
- 005: Remote Test Execution — GitHub Actions and evidence retrieval.
- 006: Independent Verification — requirement coverage, Playwright and bounded rework.

These are delivery slices, not a commitment to a fixed implementation architecture. Dogfood each usable slice on SpecForge itself.

## Open design questions
Validate installed Spec Kit conventions and Herdr interfaces before integration. Determine reliable structured agent events, workspace isolation, state persistence and recovery. Design secure GitHub Actions dispatch and exact-commit correlation, including uncommitted changes, branch cleanup and deployment suppression. Define policy boundaries and provider authentication. TypeScript, SQLite and Lua are candidates, not mandates.

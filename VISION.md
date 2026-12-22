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

Herdr is the local agent runtime and SpecForge coordinates workflows: Spec Kit artifacts, agents and the human gate. Verification tools plug in through the hook contract and stay out of the core. The core names no CI system or test tool; reference adapters (for example GitHub Actions remote test execution and Playwright verification) live in a separate repository. A contract is extracted from one real adapter rather than designed ahead of it. For now, no remote coding agents, Codespaces, custom container orchestration, replacement Spec Kit, replacement Herdr or automatic production deployment; remote agents belong to the long-term direction below, not to the current slices. A web dashboard is optional and outside the initial scope.

## Long-term direction: hybrid, platform-agnostic orchestration
This is a strategic direction, not a requirement for the current slices. It names no APIs or architecture, and it does not promise the same features on every provider.

SpecForge should grow into a vendor-agnostic and platform-agnostic hybrid agent orchestration platform. It would bridge local and remote agentic development. Local agents (for example Claude Code and Codex) and remote agents (for example GitHub Copilot and GitLab Duo) work side by side. SpecForge depends on no particular AI provider, agent runtime or DevOps platform. In one workspace, developers can:

- coordinate local and remote agents across multiple projects;
- delegate tasks through platform-independent work items and change requests;
- monitor agent activity, code reviews, CI/CD pipelines and verification results;
- keep shared context in version-controlled specifications and durable artifacts;
- keep human oversight, bounded autonomy and evidence-based completion wherever the work runs.

GitHub and GitLab are first-class integration targets. They act as remote control planes alongside local orchestration. Platform-specific concepts stay outside the core orchestration domain, so other providers can be added without reshaping SpecForge. Herdr remains the local runtime. Over time it becomes one runtime among several, behind the same boundary: the Herdr TUI is the full local integration, reachable through SpecForge's Herdr plugin (since 014), and the Herdr app is read-only (since 012).

As an open-source project, SpecForge serves both individual developers and enterprise teams, including self-hosted setups. It respects organizational security policies, access boundaries and data privacy, and stays local-first.

The goal is more than managing several coding agents: to orchestrate a governed, distributed, specification-driven software development lifecycle across different engineering environments.

## Delivery sequence
- 001: Project Discovery & Workflow Observer — read-only Neovim dashboard (done).
- 002: Semantic Specification Reader — in-context word explanations and a vocabulary list (done).
- 003: Refine Summarization — whole-file brief replacing the section summary (done).
- 004: Herdr Agent Observer — read-only Herdr integration: the agents working on each feature, their live state (including blocked), and focusing an agent's pane (done).
- 005: Feature Workspaces (done) — the rest of local agent orchestration: start a feature as one worktree, one Herdr workspace and one label, optionally with an agent, and the agent lifecycle around it.
- 006: Human Inbox (done) — every blocked agent's question in one list, answering it from Neovim (messaging: the confirmed answer is routed back to the right agent), and an append-only audit trail of every answer.
- 007: Waiting Agents & Reply Rules (done) — built on the inbox and its audit trail: agents that finish a step and ask a question (idle or done, not blocked) become waiting items in the inbox; the developer replies from Neovim with the same checks as 006; an optional per-project AI judge (off, show only, auto) reads each finished turn and either applies a reply rule the developer approved, from a shared or per-project list that grows as the developer answers, or asks them; every reply, decision and rule change is audited, and the audit view filters automatic replies. The risk classifier for permission prompts is deferred (agents' own permission modes cover it for now).
- 008: UX Improvements (done) — a design and convenience pass deferred from dogfooding 005–007: colours for agent states and active features, the agent's question highlighted in the inbox, the start line typed into a new agent through a per-preset template, and Herdr workspace names next to agents.
- 009: Explain Highlighted Text (done) — extends 002's in-context explanations: K on any v or V highlight explains the whole highlight; one sentence keeps the word explanation, 2–5 sentences within one section (at most 120 words) get a plain-terms passage explanation with word notes, saved and marked outdated like word explanations but kept out of the vocabulary list; also in the file brief window.
- 010: UX Improvements, Part Two — Project Tree (done) — the dashboard groups each repository's folders the way Git lays them out: the project (main checkout, its branch and its features), then its linked worktrees nested under it, each with its branch, workspace, agents and only the feature its branch is for (plus features changed on that branch); a missing worktree shows under its project with a way to remove it. Collapsed rows roll up their agents: the project row counts the agents of all its checkouts by state ("agents: 1 blocked, 2 working, 1 idle"), and the header line counts them across all projects, so the developer sees where agents are and what needs them without expanding anything. Separate clones stay separate projects. Replaces 001's flat "one entry per worktree" (001 FR-002).
- 011: Open-Source Release Readiness (done) — Apache-2.0, README, a release check for secrets and personal data, a proven author-address rewrite; publication on GitHub follows the Herdr gallery mod slice.
- 012: SpecForge Mod for the Herdr App (done) — a Herdr-app mod (gallery topic `herdr-mod`) that opens SpecForge's Neovim dashboard in a pane, per space; Herdr-app agents show in the dashboard read-only.
- 013: SpecForge's Internal Token Counter (done) — counts the tokens of SpecForge's own model calls (brief, explanations, judge) by kind and project, locally, with unknown usage never shown as zero.
- 014: SpecForge as a Herdr TUI Plugin (done) — a Herdr TUI plugin (marketplace topic `herdr-plugin`) that opens SpecForge's Neovim dashboard in one tab per project; the app mod (012) stays.
- 015: Find the Project from the Focused Pane (done) — the TUI plugin's key also finds the project from the folder of the pane you are in, when the workspace's folder is not in Git, and every stop is shown in a small popup that closes on any key.
- 016: Projects Stay in Sync Across Tabs (done) — a project or worktree registered or removed in any SpecForge Neovim reaches every open tab and the judge within seconds; showing a tab again and `r` re-read the registry, every project and Herdr; data that may be old shows its age.
- 017: Starting Work on Any Feature (done) — worktrees of a registered project that were made outside SpecForge show dimmed under it and are registered with one key (`a`) or all at once (`D`); `A` on a feature without a workspace opens it and starts the agent in its first pane in one step, and on a workspace whose first pane is an idle, empty shell starts the agent there instead of adding a tab.
- 018: Judge and Rules Correctness (done) — the judge's facts tell "no tasks.md yet" from "all tasks done" and show progress; saving a rule from a waiting item offers to send its reply now, and rule changes make the judge look again at waiting items; items of unknown projects say so; the starter rule is marked built-in and can be restored; a new rule's kind is a general description, with a warning when it overlaps another rule; the judge trusts the adapter's reading of the input box.
- 019: Readable UI and In-App Help (done) — every view is split into titled parts under separator lines that follow the window width; the agent's whole last message shows on a question band, and the judge's words wrap under a bar; every key hint reads `[key] word` in one style; agent rows name their workspace and tab (renamed tabs too), never Herdr IDs; colours follow a Herdr-like preset or the colour scheme and can be overridden; `?` opens a help page with a quick start, every key, every colour and the words SpecForge uses; the dashboard says which SpecForge tab runs the judge, and the other tabs list its decisions; every turn the judge reads is in the audit trail, also when it lists nothing.

Future step, numbered when it is specified:
- Evidence Hooks & Completion Gate — the requirement-linked evidence contract, the configurable gate and bounded rework, built against a first reference adapter (GitHub Actions and Playwright) kept in a separate repository.

These are delivery slices, not a commitment to a fixed implementation architecture. Dogfood each usable slice on SpecForge itself.

## Open design questions
Validate installed Spec Kit conventions before integration. Herdr's interface (0.9.5), reliable agent events and recovery are settled by 004: SpecForge re-reads Herdr's snapshot and keeps no agent state of its own. Workspace isolation is settled by 005 (Herdr-managed worktrees in sibling folders). Since 012, SpecForge also reads herdr-core (`hc ls` and `hc get`, read-only) to show agents that run in the Herdr app; the inbox, answering, the judge and workspaces still use the Herdr TUI only. Define the evidence hook contract (invocation, result format, timeouts, how a hook reports exact-commit correlation and uncommitted changes) and whether hooks are triggered by Spec Kit extension hooks, by SpecForge, or both. For the reference adapter, design secure GitHub Actions dispatch, branch cleanup and deployment suppression. Define policy boundaries and provider authentication. TypeScript, SQLite and Lua are candidates, not mandates.

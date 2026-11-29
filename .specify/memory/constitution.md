# SpecForge Constitution

## Core Principles

### I. Human intent and artifact integrity

Approved Spec Kit requirements MUST govern implementation and verification. Summaries,
explanations and any other text derived from an artifact, in any language, MUST link to the
original text, MUST be labelled as derived and MUST never silently rewrite the source.

- **Complete derived text** covers all of its source, such as a section summary. It MUST
  preserve every requirement ID, exception and uncertainty in that source.
- **Selective derived text** picks from its source, such as a file overview, and MAY omit
  detail. Every requirement ID, exception, number and quoted term it mentions MUST match
  the source. It MUST NOT contradict the source, and it MUST state the source's open
  questions and uncertainty.

Material changes MUST receive explicit human review and invalidate affected approvals and
evidence until reviewed again.

### II. Local-first agent execution

Neovim MUST be the primary interface. Coding agents MUST run locally through Herdr. Model
inference may use existing providers. Editing and lightweight checks MUST stay local.
Heavier checks MAY run elsewhere, for example in CI, through evidence hooks; where a check
runs is the hook's concern, not the core's. Remote coding agents are outside the product
boundary.

### III. Deterministic coordination

SpecForge MUST track artifact-derived phase separately from execution status. Transitions
MUST follow explicit policy and validated events. After interruption, the coordinator MUST
recover the last confirmed state and reconcile uncertain actions before retrying. Agent
prose and file existence alone MUST never establish execution success.

### IV. Bounded autonomy

A classifier may propose risk. Only explicit policy may permit an action, and the executor
MUST enforce permission at the point of action, including delegated work. Unknown decisions
MUST be denied or escalated. Changes to business rules or security boundaries, destructive
operations and production changes MUST have explicit human authorization. The audit record
MUST identify the action, session, decision, and authorizing policy or person.

### V. Isolation and security

Discovery MUST stay within user-approved directories. Concurrent features MUST use isolated
workspaces, and tests MUST use isolated environments and synthetic data. Integrations MUST
use least privilege, keep secrets out of logs, and exclude secrets and unrelated files from
uploads. Repository content, agent messages and CI output MUST be treated as untrusted
input. SpecForge MUST never automatically merge or deploy to production.

### VI. Evidence-based completion

A verifier independent of the implementer MUST map each approved requirement ID to an
appropriate check, its result, the evidence and the exact tested commit. User-visible
behaviour MUST be checked end to end with a tool suited to its interface (for example
Playwright for a browser UI). Failed checks and missing coverage MUST be visible.

Each slice gets at most two independent reviews:

1. **Review 1 (full).** The verifier checks every requirement and success criterion and
   may write new probes. Each finding MUST be classified as a **blocker** (a MUST
   requirement violated on realistic input, data loss or corruption, or a security or
   privacy breach), a **limitation** (an edge case, contrived input or heuristic gap) or a
   **note**.
2. **Review 2 (confirmation only).** The verifier checks that each Review 1 blocker is
   fixed and has a regression test, and that all suites pass. It MUST NOT explore for new
   findings; it reports a new problem only when a fix directly caused it.
3. **Decision.** After Review 2, the maintainer accepts the slice, with any limitations
   recorded, or rejects it. There is no third review. Further work becomes a new slice or
   a follow-up task.

Only blockers block a pass. Limitations and notes MUST be recorded in the slice's
verification record and approved by the maintainer. A component that is inherently
incomplete (fidelity checks, natural-language parsing, prompt behaviour) MUST be marked
best-effort in the spec, with its expected limitations stated at specification time, and
is reviewed only against that stated scope.

### VII. Replaceable integrations and a generic core

Spec Kit, Herdr, model providers and evidence hooks MUST have explicit contracts for the
capabilities a slice uses. Plans MUST validate those capabilities against installed versions
or the actual service interface. SpecForge MUST coordinate existing tools through their
published interfaces (for example Herdr's socket API, CLI and plugin manifest) and MUST NOT
depend on patching or forking them. The core MUST NOT require a specific CI system, test
tool or model provider; a preset that is only a default is allowed. Tool-specific
verification adapters MUST live outside the core repository and plug in through the hook
contract. New dependencies and abstractions MUST serve a current requirement and have a
recorded justification.

### VIII. Readable, incremental delivery

Requirements MUST use stable IDs and short, precise English. Each slice MUST deliver an
independently useful, testable outcome with the smallest design that meets its requirements.
The team MUST test each changed integration boundary, record consequential architecture
decisions and exercise each usable slice on SpecForge itself.

## Compliance checks

Plans MUST identify applicable principles and how compliance will be checked, then repeat
the Constitution Check after design. Before accepting a slice, reviewers MUST check
requirement coverage against the tested commit, inspect boundary test and dogfooding
results, and record violations or approved exceptions. An unresolved violation blocks
acceptance.

## Exceptions

Before relying on an exception, the owner MUST record the affected rule, scope, reason,
risk, compensating check and expiry condition, and obtain explicit human maintainer
approval. At expiry, the rule applies in full. Exceptions MUST NOT grant action permissions,
waive an explicit prohibition or mark missing evidence as a pass.

## Governance

This constitution governs project decisions. A proposed amendment MUST state its rationale,
affected requirements, approvals and evidence, and any migration work. A human maintainer
MUST approve it before adoption. On adoption, update the version and amendment date and
review affected artifacts. Use a major increment for incompatible rule changes or removals,
a minor increment for new principles or material extensions, and a patch for clarifications
that preserve meaning.

**Version**: 2.0.0 | **Ratified**: 2026-11-28 | **Last Amended**: 2026-11-29

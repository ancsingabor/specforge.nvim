# Feature Specification: Open-Source Release Readiness

**Feature Branch**: `011-sharing-in-gitlab-as-open-source`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description (the maintainer later corrected "gitlab" to GitHub): "Let's share our project to gitlab as open source. Ideally, it also should show up in https://herdr.dev/gallery/?type=mods but I'm open to your suggestion. Choose a licence that anyone can use, even companies who are making money from it. (I mean using it for making money, like coding a product)"

## Context

SpecForge is a Neovim plugin that coordinates Spec Kit projects and local coding agents
running in Herdr. Until now the repository has been private and local, with no remote and no
licence. The vision has always been to "stay generic enough to be open-sourced".

Two facts found while writing this spec shape its scope:

- **The Herdr gallery lists only Herdr mods.** Herdr's guide says a mod is a panel inside
  the Herdr app (a folder `mods/<name>/` with `mod.json`, `RECIPE.md` and `preview.png`),
  published in a *public GitHub repository* with the GitHub topic `herdr-mod`. The gallery
  picks such repositories up automatically. Publishing on GitHub meets the hosting rule, but
  SpecForge itself is a Neovim plugin, not a Herdr panel, so it does not qualify as a mod as
  it is.
- **Every commit in the history is authored with the maintainer's personal e-mail address.**
  Publishing the history publishes that address.

## Scope and release sequence

The maintainer decided (2026-12-09):

1. **This slice (011) makes SpecForge ready to publish but does not publish it.** It adds
   the licence, the public-facing documents and a safety check of files and history, and
   proves the author-address rewrite on a throwaway copy.
2. **A separate later slice builds a companion Herdr mod** so that SpecForge can appear in
   the Herdr gallery. It is out of scope here.
3. **Publication happens only after the mod slice is accepted.** It is a single maintainer-
   approved step that runs the safety check again, rewrites the author address over the
   whole history up to that point, and pushes the result to a new public GitHub repository.
   It belongs to the mod slice (or a follow-up task after it), not to this slice.

The rewrite is deliberately applied only at publication: commits made during the mod slice
would otherwise carry the personal address again.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - The project is legally reusable by anyone (Priority: P1)

A developer, individual or at a company, who later gets the code sees a permissive licence
that allows commercial use, a README that explains what SpecForge does and how to install it,
and a note on how to contribute. They can build their own (paid) product with it without
asking the maintainer.

**Why this priority**: Without a clear licence nobody can legally use the code, and without
a README nobody can use it in practice.

**Independent Test**: On the release candidate, read the `LICENSE`, `NOTICE`, README and
contribution note; follow the README install steps into a clean Neovim and open the
dashboard.

**Acceptance Scenarios**:

1. **Given** the release candidate, **When** a reader checks the licence, **Then** it is the
   Apache License 2.0, which allows commercial use, modification, redistribution and
   private use.
2. **Given** a clean Neovim setup with the stated prerequisites, **When** a developer
   follows the README install steps, **Then** `:SpecForge` opens the dashboard.
3. **Given** the README, **When** a reader looks for the project's status, **Then** it says
   the project is early and single-maintainer and names the tested Neovim, Spec Kit and
   Herdr versions.

---

### User Story 2 - Nothing private can leak at publication (Priority: P1)

The maintainer runs a pre-publication check on the release candidate. It reports anything in
the files or the history that looks private: secrets, tokens, personal e-mail addresses,
personal machine paths, editor/OS artefacts and third-party content with its own licence.
The maintainer resolves or accepts each finding. The author-address rewrite is shown to work
on a throwaway copy, so it is ready for publication day.

**Why this priority**: Publishing is hard to undo (copies, caches, forks). The constitution
(V) requires secrets and unrelated files to be excluded from uploads, and (IV) requires
explicit human authorization for outward-facing actions.

**Independent Test**: Run the check on a test copy with a planted fake secret and a planted
personal e-mail; both are reported. Run it on the release candidate; every finding has a
recorded decision. Run the rewrite on a throwaway copy; no commit there carries the personal
address, and the original repository is unchanged.

**Acceptance Scenarios**:

1. **Given** a release candidate, **When** the pre-publication check runs, **Then** it lists
   every finding with its file or commit.
2. **Given** a secret that was committed and later deleted, **When** the check runs, **Then**
   it is reported by commit.
3. **Given** a throwaway copy of the repository, **When** the author-address rewrite runs,
   **Then** every commit author and committer address is the maintainer's GitHub no-reply
   address, file contents are identical, and the working repository and its worktrees are
   untouched.
4. **Given** this slice is complete, **When** anyone looks for a public remote, **Then**
   none exists: nothing was pushed.

---

### Edge Cases

- A file is the maintainer's own private note (for example the original prompt files
  `CONSTITUTION_PROMPT.md`, `FEATURE_001_SPECIFY_PROMPT.md`): the maintainer decides keep or
  remove; the default is to keep only what serves readers of the project.
- Example paths such as `/Users/me/...` in specs are illustrative, not personal; they are
  reported but may be accepted as-is.
- Third-party content in the repository (copied text, vendored code, generated files) has
  its own licence: it MUST be listed and either be compatible with Apache 2.0 or be removed.
- Agent configuration folders in the repository (`.claude/`, `.agents/`, `.specify/`) are
  part of the Spec Kit workflow; they are published only if they contain nothing private.
- Commits arrive after this slice (the mod slice): the check and the rewrite MUST work on
  whatever history exists at publication, not on a list fixed today.
- Other branches and worktrees exist at publication: the procedure states which branches are
  published (default: `main` only) and how local branches are re-synced after the rewrite.

## Requirements *(mandatory)*

### Functional Requirements

**Licence**

- **FR-001**: The project MUST be licensed under the **Apache License 2.0**. It lets anyone,
  including companies, use, modify, redistribute and sell products built with SpecForge, adds
  an explicit patent grant, and matches Herdr's own licence.
- **FR-002**: The repository MUST contain the full licence text in a top-level `LICENSE` file
  and a `NOTICE` file naming the copyright holder, and the README MUST state the licence.
- **FR-003**: Every file in the release candidate MUST be either the maintainer's own work
  under that licence or listed with its own compatible licence.

**Public-facing documents**

- **FR-004**: The repository MUST contain a README in English that states: what SpecForge
  does, the prerequisites (Neovim, Spec Kit, Herdr and the versions tested), how to install
  and start it, the main commands, its status (early, single-maintainer), and the licence.
- **FR-005**: The repository MUST contain a short contribution note saying how to report
  issues and propose changes, and that contributions are accepted under the project licence.
- **FR-006**: The README MUST NOT claim endorsement by Herdr, Spec Kit or any other project.

**Pre-publication safety**

- **FR-007**: A repeatable pre-publication check MUST scan the release candidate's files and
  its full history for secrets, credentials, personal e-mail addresses, personal machine
  paths and editor/OS artefacts, and report each finding with its location.
- **FR-008**: Each finding on the current release candidate MUST be resolved (removed or
  rewritten) or explicitly accepted by the maintainer, and the decisions MUST be recorded in
  the slice's verification record.
- **FR-009**: A documented, repeatable procedure MUST rewrite the author and committer
  address of every commit to the maintainer's GitHub no-reply address, leaving file contents
  unchanged. In this slice it MUST run only on a throwaway copy.
- **FR-010**: A written publication checklist MUST list the steps for publication day:
  re-run the check, resolve findings, rewrite on a fresh copy, create the public GitHub
  repository, push the published branches, and set its description and topics. Each
  outward-facing step MUST require the maintainer's explicit approval.

**Not publishing yet**

- **FR-011**: This slice MUST NOT create a public repository, add a public remote or push
  anywhere. Publication waits until the companion Herdr mod slice is accepted.
- **FR-012**: The vision's delivery sequence MUST record the companion Herdr mod slice and
  that publication follows it.

### Key Entities

- **Release candidate**: the exact set of files and history that would become public.
- **Scan finding**: a location (file or commit), a kind (secret, e-mail, path, artefact,
  third-party licence) and the maintainer's decision (removed, rewritten, accepted).
- **Publication checklist**: the ordered steps for publication day, each with its approval
  point.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A developer new to the project goes from the README to an open SpecForge
  dashboard in under 15 minutes, given the prerequisites are installed.
- **SC-002**: The check reports 100% of planted test findings (at least one secret, one
  personal e-mail, one personal path, one deleted-but-committed secret).
- **SC-003**: On the release candidate, 100% of findings have a recorded decision and none
  is an unresolved secret or credential.
- **SC-004**: After the trial rewrite, 0 commits in the throwaway copy carry the personal
  address, and the trees of the original and rewritten tips are identical.
- **SC-005**: At the end of the slice, the repository has 0 public remotes.

## Assumptions

- The maintainer publishes later under their own GitHub account and chooses the repository
  name; it stays "SpecForge" (e.g. `specforge.nvim`) unless taken. The folder and branch keep
  the name `011-sharing-in-gitlab-as-open-source` from the original wording; renaming them
  is not worth the churn.
- The maintainer's GitHub no-reply address is supplied by the maintainer when the trial
  rewrite runs.
- The copyright holder is the maintainer personally; no employer owns the work.
- Spec, plan and verification documents under `specs/` are published: they show how the
  project is built and are useful to readers.
- Herdr's gallery rules were read from herdr.dev's guide on 2026-12-09 (public GitHub repo,
  topic `herdr-mod`, mod = Herdr app panel); the mod slice re-checks them.
- Ongoing release automation, CI and plugin-manager registry listings are out of scope.
- No code behaviour of SpecForge changes in this slice.

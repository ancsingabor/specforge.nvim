# Contributing to SpecForge

Thank you for your interest. SpecForge is an early, single-maintainer project.

## Reporting issues

Use the GitHub issue tracker. Say what you did, what you expected and what happened, and
include your Neovim, Herdr and Spec Kit versions.

## Proposing changes

- Open a pull request against `main`.
- Each change is a Spec Kit slice: a folder `specs/NNN-<name>/` with its specification, plan,
  tasks and verification record. The rules for every slice are in
  `.specify/memory/constitution.md`.
- Run `sh tests/offline.sh` before you open the pull request. Every suite must pass.

## Licence of contributions

By contributing you agree that your contribution is licensed under the Apache License 2.0
(section 5 of the licence).

# Releasing SpecForge on GitHub

The publication checklist (Feature 011, FR-010). It is followed by hand on publication day.
Nothing in it is automated by SpecForge (constitution IV).

**Rule for every step marked [approve]:** do it only after the maintainer says yes in this
session. Approval for one step does not cover the next.

## Preconditions

- The Herdr gallery mod slice is accepted (publication follows it; see `VISION.md`).
- `main` is clean: no uncommitted changes, and every feature branch to publish is merged.
- `sh tests/offline.sh` passes.
- `gitleaks` (8.30 or later) is installed.

## Steps

1. Run `release/check.sh` in a checkout of `main` (its file rules read the working tree, not
   the tip of `--branch`). For each `open` finding, either fix it (remove
   or reword the file, rotate and remove any secret) or, if it is safe to publish, add a line
   to `release/accepted.txt` (`<kind> <path> # <reason>`). Repeat until it prints `0 open`.
   Authors show as `to rewrite`; that is expected. Record the decisions in the release's
   verification record.
2. Get the GitHub no-reply address: on GitHub, Settings → Emails, turn on "Keep my email
   addresses private" and copy the address of the form
   `<id>+<handle>@users.noreply.github.com`.
3. Rewrite the history into a fresh folder outside the repository:
   `release/rewrite.sh . <fresh dir> "Ancsin Gábor" <address>`. `--branch` takes a branch
   name (default `main`), not `HEAD`.
   It must end with `tree … unchanged`.
4. Check the copy:
   `release/check.sh --repo <fresh dir> --published --author-email <address>`.
   It must exit 0.
5. In the copy, replace `<owner>/<repo>` in `README.md` with the real repository, and commit
   it there (the copy's `user.email` is already the no-reply address). Then run step 4
   again, so that this commit is checked too.
6. **[approve]** Create the public repository on GitHub. Do not let GitHub generate a README,
   licence or `.gitignore`. Set the description and the topics `neovim`, `neovim-plugin`,
   `spec-kit` and `herdr`, and `herdr-mod` only if the mod lives in this repository.
7. **[approve]** From the copy: `git remote add origin <repository URL>` and
   `git push -u origin main`.
8. Open the repository page while signed out: it shows "Apache-2.0", and the README renders.
9. **[approve]** Re-sync local work to the published history (this resets branches and
   removes worktrees). In the original repository, fetch the published `main` and reset the
   local `main` to it; move unmerged feature branches onto it (or delete them if they are
   merged); remove stale worktrees; and run `git config user.email <address>` so that new
   commits use the no-reply address.
10. **[approve]** Announce the release in Herdr's Discord, with the link.

## Notes

- The rewrite changes every commit id. Anything that refers to an old commit id (for example
  a verification record) keeps pointing at the old history.
- Only `main` is published. Feature branches are already merged into it.
- `release/check.sh` and `release/rewrite.sh` never push and never contact the network.

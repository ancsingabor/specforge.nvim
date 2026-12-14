#!/bin/sh
# Feature 011: author-address rewrite on a fresh copy (research R6,
# contracts/release-tools.md). Clones one branch of the source (as main)
# into a new folder without hard links, sets the author and committer of
# every commit to the given name and GitHub no-reply address, and checks
# that the commit count and the tip tree are unchanged. It never writes to
# the source repository and never contacts the network.
#
#   release/rewrite.sh [--branch <name>] <source-repo> <dest-dir> <author-name> <author-email>
#
# --branch takes a branch name (default main), not HEAD or a commit.
#
# Exit: 0 done, 1 a post-check failed (the copy is kept for inspection),
# 2 usage error.
set -eu

usage() {
  echo "usage: release/rewrite.sh [--branch <name>] <source-repo> <dest-dir> <author-name> <author-email>" >&2
  exit 2
}
die() {
  echo "rewrite: $*" >&2
  exit 2
}

branch=main
if [ "${1-}" = --branch ]; then
  [ $# -ge 2 ] || usage
  branch=$2
  shift 2
fi
[ $# -eq 4 ] || usage
src=$1 dest=$2 name=$3 email=$4

[ -e "$dest" ] && die "destination exists: $dest"
# Only <id>+<handle>@ or <handle>@ before the suffix (Review 1 L5).
printf '%s\n' "$email" | grep -qxE '([0-9]+\+)?[A-Za-z0-9-]+@users\.noreply\.github\.com' ||
  die "the address must be a GitHub no-reply address (<id>+<handle>@users.noreply.github.com)"
[ -n "$name" ] || die "the author name is empty"
git -C "$src" rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository: $src"

# The copy must not land inside the source checkout or its Git folder (Review 1 L6).
dest_parent=$(cd "$(dirname "$dest")" 2>/dev/null && pwd -P) || die "the parent folder of $dest does not exist"
dest_abs=$dest_parent/$(basename "$dest")
src_top=$(cd "$src" && git rev-parse --show-toplevel 2>/dev/null) && src_top=$(cd "$src_top" && pwd -P) || src_top=
src_git=$(cd "$src" && cd "$(git rev-parse --git-common-dir)" && pwd -P)
for inside in "$src_top" "$src_git"; do
  [ -n "$inside" ] || continue
  case $dest_abs/ in "$inside"/*) die "the destination is inside the source repository: $dest" ;; esac
done
git -C "$src" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null || die "no branch '$branch' in $src"

# Read-only facts about the source.
src_count=$(git -C "$src" rev-list --count "refs/heads/$branch")
src_tree=$(git -C "$src" rev-parse "refs/heads/$branch^{tree}")

git clone --quiet --no-local --no-tags --single-branch --branch "$branch" "$src" "$dest"
if [ "$branch" != main ]; then
  git -C "$dest" branch -m "$branch" main
fi

# The values reach the filter through the environment, never through the
# filter text itself.
RW_NAME=$name RW_EMAIL=$email
export RW_NAME RW_EMAIL
(
  cd "$dest"
  FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch -f --env-filter '
GIT_AUTHOR_NAME=$RW_NAME
GIT_AUTHOR_EMAIL=$RW_EMAIL
GIT_COMMITTER_NAME=$RW_NAME
GIT_COMMITTER_EMAIL=$RW_EMAIL
export GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
' -- main >/dev/null 2>&1
  git update-ref -d refs/original/refs/heads/main 2>/dev/null || true
  git remote remove origin
  git reflog expire --expire=now --all
  git gc --prune=now --quiet
  git config user.name "$name"
  git config user.email "$email"
)

fail() {
  echo "rewrite: post-check failed: $*; the copy is kept at $dest" >&2
  exit 1
}
count=$(git -C "$dest" rev-list --count main)
[ "$count" = "$src_count" ] || fail "$count commits, the source has $src_count"
tree=$(git -C "$dest" rev-parse "main^{tree}")
[ "$tree" = "$src_tree" ] || fail "the tip tree differs from the source"
addrs=$(git -C "$dest" log --format='%ae%n%ce' main | sort -u)
[ "$addrs" = "$email" ] || fail "some commits carry another address"
[ -z "$(git -C "$dest" for-each-ref refs/original)" ] || fail "refs/original remains"

short=$(printf '%s' "$tree" | cut -c1-7)
echo "rewrite: $count commits, tree $short unchanged, authors -> $email"

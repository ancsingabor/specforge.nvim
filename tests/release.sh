#!/bin/sh
# Feature 011 (Open-Source Release Readiness) acceptance suite: cases C1–C5
# of specs/011-sharing-in-gitlab-as-open-source/quickstart.md.
#   C1 planted findings · C2 accepted findings · C3 trial rewrite
#   C4 rewrite guards  · C5 README manual install opens the dashboard
# Every case works in one temporary folder with scratch repositories and
# synthetic data; git never reads the maintainer's configuration.
#
# No planted value appears literally in this file (analysis I1): each is
# built at run time from parts, so release/check.sh run on SpecForge itself
# does not report this file.
# Exit status: nonzero if any case fails.
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd -P)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/specforge-release.XXXXXX")
WORK=$(cd "$WORK" && pwd -P)
trap 'rm -rf "$WORK"' EXIT INT TERM

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Alice GIT_COMMITTER_NAME=Alice
export GIT_AUTHOR_EMAIL=alice.personal@gmail.test GIT_COMMITTER_EMAIL=alice.personal@gmail.test
CHECK=$ROOT/release/check.sh
REWRITE=$ROOT/release/rewrite.sh
NOREPLY=1+alice@users.noreply.github.com

status=0
pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1: $2"
  status=1
}
scratch_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
}
commit() {
  git -C "$1" add -A
  git -C "$1" commit -q -m "$2"
}
# expect NAME FILE REGEX: FILE has a line matching REGEX (grep -E).
expect() {
  if grep -qE -- "$3" "$2"; then pass "$1"; else fail "$1" "no line matches /$3/"; cat "$2"; fi
}
# refute NAME FILE TEXT: FILE does not contain TEXT (fixed string).
refute() {
  if grep -qF -- "$3" "$2"; then fail "$1" "output contains it"; else pass "$1"; fi
}
# run OUTFILE cmd...: runs cmd, stdout and stderr to OUTFILE; sets $rc.
run() {
  out=$1
  shift
  rc=0
  "$@" >"$out" 2>&1 || rc=$?
}
exit_is() { # NAME EXPECTED
  if [ "$rc" -eq "$2" ]; then pass "$1"; else fail "$1" "exit $rc, expected $2"; cat "$out"; fi
}

# Planted values, built from parts (I1). The AWS key looks random and has
# no EXAMPLE in it (U3).
AT='@'
s_ak="AK""IA$(printf '%s' 'h7kq2zrx5mwt3pld' | tr 'a-z' 'A-Z')"
s_sk="$(printf '%s' 'w9QeZt4rLm2XvBn7Ks1PdJ6yHf3GcA8uTo5iRe0N' | tr 'A-Za-z' 'N-ZA-Mn-za-m')"
s_gh="gh""p_$(printf '%s' 'r8Tz4Kq1Wm9Xb2Nc7Vy5Lp3Hs6Dg0Fj8Qa4E' | tr 'A-Za-z' 'N-ZA-Mn-za-m')"
p_mail="bob.private${AT}gmail.com"
p_home="/Us""ers/alice/work/x"

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "FAIL gitleaks not found (needed by release/check.sh)"
  exit 1
fi

# --- C1 planted findings (SC-002) -----------------------------------------
c1=$WORK/c1
scratch_repo "$c1"
printf 'TOKEN=%s\n' "$s_gh" >"$c1/old.env"
commit "$c1" "add old env"
rm "$c1/old.env"
commit "$c1" "remove old env"
printf 'return {\n  aws_access_key_id = "%s",\n  aws_secret_access_key = "%s",\n}\n' "$s_ak" "$s_sk" >"$c1/config.lua"
printf 'Contact: %s\n' "$p_mail" >"$c1/notes.md"
printf 'Run it from %s/ first.\n' "$p_home" >"$c1/doc.md"
printf '.DS_Store\n*.log\n' >"$c1/.gitignore"
commit "$c1" "add files"
printf 'key %s\n' "$s_ak" >"$c1/ignored.log"
printf 'key %s\n' "$s_ak" >"$c1/.DS_Store"

run "$WORK/c1.out" "$CHECK" --repo "$c1"
exit_is "C1 exit 1 with open findings" 1
expect "C1 secret in file" "$out" '^open +secret +file +config\.lua[:@ ]'
expect "C1 e-mail in file" "$out" '^open +email +file +notes\.md[:@ ]'
expect "C1 path in file" "$out" '^open +path +file +doc\.md[:@ ]'
expect "C1 deleted secret in history" "$out" '^open +secret +history +old\.env[:@ ]'
refute "C1 untracked file not reported" "$out" "ignored.log"
refute "C1 ignored file not reported" "$out" ".DS_Store"
refute "C1 key redacted" "$out" "$s_ak"
refute "C1 token redacted" "$out" "$s_gh"
refute "C1 e-mail redacted" "$out" "$p_mail"
c1_open=$(sed -n 's/^release-check: \([0-9]*\) open.*/\1/p' "$out")

self=$WORK/self
scratch_repo "$self"
cp "$ROOT/tests/release.sh" "$self/release.sh"
commit "$self" "copy of the test"
run "$WORK/self.out" "$CHECK" --repo "$self"
if grep -qE '^(open|accepted) +(secret|email|path) ' "$out"; then
  fail "C1 self-check: tests/release.sh has no planted value" "reported"
  cat "$out"
else
  pass "C1 self-check: tests/release.sh has no planted value"
fi

# --- C2 accepted findings (R5) --------------------------------------------
mkdir -p "$c1/release"
printf '# decisions\npath doc.md # example\n' >"$c1/release/accepted.txt"
run "$WORK/c2.out" "$CHECK" --repo "$c1"
expect "C2 path accepted" "$out" '^accepted +path +file +doc\.md[:@ ]'
c2_open=$(sed -n 's/^release-check: \([0-9]*\) open.*/\1/p' "$out")
if [ -n "$c1_open" ] && [ "$c2_open" = $((c1_open - 1)) ]; then
  pass "C2 one fewer open finding"
else
  fail "C2 one fewer open finding" "C1 $c1_open open, C2 $c2_open open"
fi
printf 'path doc.md # example\nsecret config.lua # x\n' >"$c1/release/accepted.txt"
run "$WORK/c2b.out" "$CHECK" --repo "$c1"
exit_is "C2 accepted secret is an error" 2
expect "C2 says cannot accept secret" "$out" 'cannot accept secret'
printf 'path doc.md # asked %s\n' "$p_mail" >"$c1/release/accepted.txt"
run "$WORK/c2c.out" "$CHECK" --repo "$c1"
exit_is "C2 e-mail in accepted file is an error" 2

# --- C3 trial rewrite (SC-004) --------------------------------------------
src=$WORK/src
scratch_repo "$src"
for i in 1 2 3; do
  printf 'line %s\n' "$i" >>"$src/a.txt"
  commit "$src" "commit $i"
done
git -C "$src" checkout -q -b topic
printf 'topic\n' >"$src/b.txt"
commit "$src" "topic commit"
git -C "$src" checkout -q main
refs_before=$( (git -C "$src" for-each-ref; cat "$src/.git/HEAD") | shasum)

run "$WORK/c3.out" "$REWRITE" "$src" "$WORK/out" "Alice" "$NOREPLY"
exit_is "C3 rewrite exit 0" 0
expect "C3 rewrite summary" "$out" '^rewrite: 3 commits, tree [0-9a-f]+ unchanged, authors -> '
addrs=$(git -C "$WORK/out" log --format='%ae %ce' main | sort -u)
if [ "$addrs" = "$NOREPLY $NOREPLY" ]; then pass "C3 only the no-reply address"; else fail "C3 only the no-reply address" "$addrs"; fi
if [ "$(git -C "$WORK/out" rev-parse 'main^{tree}')" = "$(git -C "$src" rev-parse 'main^{tree}')" ]; then
  pass "C3 tree unchanged"
else
  fail "C3 tree unchanged" "tree differs"
fi
if [ -z "$(git -C "$WORK/out" remote)" ] && [ -z "$(git -C "$WORK/out" for-each-ref refs/original)" ]; then
  pass "C3 no origin remote and no refs/original"
else
  fail "C3 no origin remote and no refs/original" "found"
fi

run "$WORK/c3b.out" "$REWRITE" --branch topic "$src" "$WORK/out2" "Alice" "$NOREPLY"
exit_is "C3 --branch topic exit 0" 0
if [ "$(git -C "$WORK/out2" rev-parse 'main^{tree}')" = "$(git -C "$src" rev-parse 'topic^{tree}')" ] &&
  [ "$(git -C "$WORK/out2" rev-list --count main)" = 4 ]; then
  pass "C3 --branch topic becomes main with 4 commits"
else
  fail "C3 --branch topic becomes main with 4 commits" "mismatch"
fi

run "$WORK/c3c.out" "$CHECK" --repo "$WORK/out" --published --author-email "$NOREPLY"
exit_is "C3 published check passes" 0
run "$WORK/c3d.out" "$CHECK" --repo "$WORK/out" --published --author-email "other@users.noreply.github.com"
exit_is "C3 published check with another address fails" 1

refs_after=$( (git -C "$src" for-each-ref; cat "$src/.git/HEAD") | shasum)
if [ "$refs_before" = "$refs_after" ]; then pass "C3 source refs unchanged"; else fail "C3 source refs unchanged" "changed"; fi

# --- C4 rewrite guards ------------------------------------------------------
run "$WORK/c4a.out" "$REWRITE" "$src" "$WORK/out" "Alice" "$NOREPLY"
exit_is "C4 existing destination refused" 2
run "$WORK/c4b.out" "$REWRITE" "$src" "$WORK/out3" "Alice" "alice@gmail.test"
exit_is "C4 non-no-reply address refused" 2
run "$WORK/c4c.out" "$REWRITE" "$src" "$WORK/out4" "Alice" "bob${AT}gmail.com@users.noreply.github.com"
exit_is "C4 embedded personal address refused (L5)" 2
run "$WORK/c4d.out" "$REWRITE" "$src" "$src/inside" "Alice" "$NOREPLY"
exit_is "C4 destination inside the source refused (L6)" 2
if [ ! -e "$WORK/out3" ] && [ ! -e "$WORK/out4" ] && [ ! -e "$src/inside" ]; then pass "C4 nothing created"; else fail "C4 nothing created" "out3 exists"; fi
refs_after=$( (git -C "$src" for-each-ref; cat "$src/.git/HEAD") | shasum)
if [ "$refs_before" = "$refs_after" ]; then pass "C4 source unchanged"; else fail "C4 source unchanged" "changed"; fi

# --- C6 Review 1 regressions (B1, B2, S1–S4) ------------------------------
c6=$WORK/c6
scratch_repo "$c6"
printf 'base\n' >"$c6/main" # a tracked file named like the branch (S1)
commit "$c6" "base"
git -C "$c6" checkout -q -b side
printf 'side\n' >"$c6/side.txt"
commit "$c6" "side"
git -C "$c6" checkout -q main
printf 'main\n' >"$c6/m.txt"
commit "$c6" "main side"
git -C "$c6" merge -q --no-ff --no-commit side >/dev/null 2>&1
printf 'TOKEN=%s\n' "$s_gh" >"$c6/merged.env"
printf 'Ping %s\n' "$p_mail" >"$c6/merged.md"
git -C "$c6" add -A
git -C "$c6" commit -q -m "merge side" # an evil merge (B1)
git -C "$c6" rm -q merged.env merged.md
commit "$c6" "drop merged files"
git -C "$c6" commit -q --allow-empty -m "rotate $s_ak and run in $p_home" # B2, S4
printf 'TOKEN=%s # gitleaks''":allow"\n' "$s_gh" | tr -d '"' >"$c6/allowed.txt"
printf '[allowlist]\npaths = ["allowed.txt"]\n' >"$c6/.gitleaks.toml" # S2
printf '*.md -diff\n' >"$c6/.gitattributes"
printf 'Mail %s\n' "$p_mail" >"$c6/hidden.md" # S3
printf 'x\000cd /Us''ers/carol\n' >"$c6/blob.dat" # S3 binary, S4 no slash
commit "$c6" "more files"
run "$WORK/c6.out" "$CHECK" --repo "$c6"
exit_is "C6 exit 1" 1
expect "C6 secret added by a merge (B1)" "$out" '^open +secret +history +merged\.env[:@ ]'
expect "C6 e-mail added by a merge (B1)" "$out" '^open +email +history +merged\.md[:@ ]'
expect "C6 secret in a commit message, with its commit (B2, R-L1)" "$out" '^open +secret +history +\(message\)@[0-9a-f]{7}'
expect "C6 path in a commit message (S4)" "$out" '^open +path +history +\(message\)@'
expect "C6 repository config cannot allow a secret (S2)" "$out" '^open +secret +file +allowed\.txt[:@ ]'
expect "C6 -diff file scanned (S3)" "$out" '^open +email +file +hidden\.md[:@ ]'
expect "C6 binary file and path without slash (S3, S4)" "$out" '^open +path +file +blob\.dat[:@ ]'
refute "C6 no git error (S1)" "$out" "ambiguous argument"
refute "C6 message secret redacted" "$out" "$s_ak"
mkdir -p "$c6/release"
printf 'email (message) # all\n' >"$c6/release/accepted.txt"
run "$WORK/c6b.out" "$CHECK" --repo "$c6"
exit_is "C6 accepting every message e-mail is an error (L4)" 2

# --- C5 README manual install (US1-2, R7) -----------------------------------
mkdir -p "$WORK/home" "$WORK/config" "$WORK/data" "$WORK/state"
run "$WORK/c5.out" env -u HERDR_SOCKET_PATH HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" \
  XDG_DATA_HOME="$WORK/data" XDG_STATE_HOME="$WORK/state" \
  nvim --headless --clean --cmd "set rtp^=$ROOT" --cmd "runtime plugin/specforge.lua" \
  -c 'SpecForge' \
  -c "lua for _, b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype == 'specforge' then vim.cmd('qall!') end end vim.cmd('cquit 1')"
exit_is "C5 :SpecForge opens the dashboard" 0

exit "$status"

#!/bin/sh
# Feature 011: pre-publication release check (contracts/release-tools.md).
# Scans the tracked files of the working tree and the history of one branch
# for secrets (gitleaks, research R3), e-mail addresses, personal paths,
# artefacts, prompt files, third-party content and commit authors (R4).
# Decisions come from <repo>/release/accepted.txt (R5). Every match is
# printed redacted. The check never writes to the repository and never
# contacts the network.
#
#   release/check.sh [--candidate | --published --author-email <addr>]
#                    [--repo <dir>] [--branch <name>]
#
# Exit: 0 nothing open, 1 open findings (or, with --published, an author
# mismatch), 2 usage or tool error.
set -eu
# Byte-wise matching: binary files are scanned as text (Review 1 S3).
LC_ALL=C
export LC_ALL

usage() {
  echo "usage: release/check.sh [--candidate | --published --author-email <addr>] [--repo <dir>] [--branch <name>]" >&2
  exit 2
}
die() {
  echo "release-check: $*" >&2
  exit 2
}

mode=candidate
author=
repo=
branch=main
while [ $# -gt 0 ]; do
  case $1 in
    --candidate) mode=candidate ;;
    --published) mode=published ;;
    --author-email) [ $# -ge 2 ] || usage; author=$2; shift ;;
    --repo) [ $# -ge 2 ] || usage; repo=$2; shift ;;
    --branch) [ $# -ge 2 ] || usage; branch=$2; shift ;;
    -h | --help) usage ;;
    *) echo "release-check: unknown argument: $1" >&2; usage ;;
  esac
  shift
done
[ "$mode" = published ] && [ -z "$author" ] && die "--published needs --author-email"
[ "$mode" = candidate ] && [ -n "$author" ] && die "--author-email needs --published"

if [ -z "$repo" ]; then
  repo=$(dirname "$0")/..
fi
[ -d "$repo" ] || die "not a directory: $repo"
repo=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || die "not a git repository: $repo"
repo=$(cd "$repo" && pwd -P)
git -C "$repo" rev-parse --verify --quiet "$branch^{commit}" >/dev/null || die "no such branch: $branch"
command -v gitleaks >/dev/null 2>&1 || die "gitleaks not found"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/release-check.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

# The rules (R4). No interval expressions, so grep and awk agree.
EMAIL_RE='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z][A-Za-z]+'
# Public or reserved addresses that are never findings (lower case).
EMAIL_EXCL='^noreply@anthropic\.com$|@users\.noreply\.github\.com$|@example\.(com|org|net)$|\.(test|invalid|example|localhost)$|^git@github\.com$'
# A home folder name, with or without a trailing slash (Review 1 S4).
PATH_RE='/(Users|home)/[^/ )`'"'"'"]+'
ARTEFACT_RE='(^|/)(\.DS_Store|Thumbs\.db|Session\.vim|\.netrwhist|[^/]*\.sw[op]|[^/]*~|[^/]*\.log|\.env|\.env\.[^/]*)$|(^|/)\.(idea|vscode)/'
PROMPT_RE='^[^/]*_PROMPT\.md$'
export EMAIL_RE EMAIL_EXCL PATH_RE ARTEFACT_RE

g() { git -C "$repo" -c core.quotepath=off "$@"; }
# Run a git command into a file; any git error stops the check (Review 1 S1).
gout() { # $1 file, rest: git arguments
  gout_file=$1
  shift
  g "$@" >"$gout_file" 2>"$tmp/git.err" || { cat "$tmp/git.err" >&2; die "git $1 failed"; }
}

# gitleaks with a fixed configuration: no repository config, no
# .gitleaksignore, no gitleaks:allow comments (Review 1 S2).
unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
: >"$tmp/gitleaksignore"
GL_CONF=$(cd "$(dirname "$0")" && pwd -P)/gitleaks.toml
[ -f "$GL_CONF" ] || die "missing $GL_CONF"
gl() { # gitleaks <mode> ... with the fixed options
  gl_mode=$1
  shift
  gitleaks "$gl_mode" "$@" --config "$GL_CONF" --gitleaks-ignore-path "$tmp/gitleaksignore" --ignore-gitleaks-allow \
    --redact --no-banner --log-level error --exit-code 0 --report-format json >/dev/null 2>"$tmp/gl.err" ||
    { cat "$tmp/gl.err" >&2; die "gitleaks $gl_mode failed"; }
}

# --- Accepted findings (R5) ----------------------------------------------
accepted=$tmp/accepted
printf '#\t#\n' >"$accepted" # sentinel: keeps the awk NR == FNR test right
if [ -f "$repo/release/accepted.txt" ]; then
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case $line in '' | '#'*) continue ;; esac
    if printf '%s\n' "$line" | grep -oE "$EMAIL_RE" | tr 'A-Z' 'a-z' | grep -qvE "$EMAIL_EXCL"; then
      die "release/accepted.txt:$n contains an e-mail address"
    fi
    set -f
    # shellcheck disable=SC2086
    set -- ${line%%#*}
    set +f
    [ $# -ge 2 ] || die "release/accepted.txt:$n: expected '<kind> <path> # <reason>'"
    if [ "$1" = email ] && [ "$2" = '(message)' ]; then
      die "release/accepted.txt:$n: cannot accept every e-mail in commit messages"
    fi
    case $1 in
      secret | author) die "release/accepted.txt:$n: cannot accept $1" ;;
      email | path | artefact | prompt | third-party) printf '%s\t%s\n' "$1" "$2" >>"$accepted" ;;
      *) die "release/accepted.txt:$n: unknown kind '$1'" ;;
    esac
  done <"$repo/release/accepted.txt"
fi

# --- Candidates: kind <TAB> where <TAB> path <TAB> location <TAB> match ----
cand=$tmp/candidates
: >"$cand"
gout "$tmp/tracked" ls-files

# Secrets in tracked files (gitleaks dir; untracked and ignored files dropped).
gl_parse() { # $1 report, $2 where
  awk -v where="$2" '
    function val(s) { sub(/^[^:]*: *"?/, "", s); sub(/"?,? *$/, "", s); return s }
    /"StartLine":/ { line = val($0); got = 1 }
    /"File":/ { file = val($0) }
    /"Commit":/ { commit = substr(val($0), 1, 7) }
    # "-" for an empty field: read with IFS=tab would drop it (Review 2 R-L1).
    /^ *},? *$/ { if (got) print (file == "" ? "-" : file) "\t" line "\t" (commit == "" ? "-" : commit); got = 0; file = ""; line = ""; commit = "" }
  ' "$1"
}
gl dir "$repo" --report-path "$tmp/gl-dir.json"
gl_parse "$tmp/gl-dir.json" file | while IFS="$(printf '\t')" read -r f l c; do
  rel=${f#"$repo"/}
  if grep -qxF -- "$rel" "$tmp/tracked"; then
    printf 'secret\tfile\t%s\t%s:%s\tREDACTED\n' "$rel" "$rel" "$l"
  fi
done >>"$cand"

# Own rules over tracked files (working tree, uncommitted edits included).
# Binary files and files marked -diff are read as text (Review 1 S3).
grep_files() { # $1 kind, $2 regex
  rc=0
  g grep -n -a --no-textconv -o -E -e "$2" -- . >"$tmp/grep" 2>"$tmp/git.err" || rc=$?
  [ "$rc" -le 1 ] || { cat "$tmp/git.err" >&2; die "git grep failed"; }
  awk -v k="$1" '
    { i = index($0, ":"); p = substr($0, 1, i - 1); r = substr($0, i + 1)
      j = index(r, ":"); print k "\tfile\t" p "\t" p ":" substr(r, 1, j - 1) "\t" substr(r, j + 1) }' "$tmp/grep"
}
grep_files email "$EMAIL_RE" >>"$cand"
grep_files path "$PATH_RE" >>"$cand"
grep -E "$ARTEFACT_RE" "$tmp/tracked" | awk '{ print "artefact\tfile\t" $0 "\t" $0 "\t-" }' >>"$cand" || true
grep -E "$PROMPT_RE" "$tmp/tracked" | awk '{ print "prompt\tfile\t" $0 "\t" $0 "\t-" }' >>"$cand" || true

# Third-party (R2): once per top folder, except files THIRD_PARTY.md names
# under "## This project's own files".
own=$tmp/own
: >"$own"
if [ -f "$repo/THIRD_PARTY.md" ]; then
  awk '/^## /{ on = ($0 ~ /^## This project.s own files/) ; next }
       on && /^- `/ { s = $0; sub(/^- `/, "", s); sub(/`.*$/, "", s); print s }' "$repo/THIRD_PARTY.md" >"$own"
fi
for top in .specify/ .claude/skills/ .agents/skills/; do
  case $top in
    .specify/) re='^\.specify/' ;;
    .claude/skills/) re='^\.claude/skills/speckit-' ;;
    *) re='^\.agents/skills/speckit-' ;;
  esac
  if grep -E "$re" "$tmp/tracked" | grep -vxF -f "$own" | grep -q .; then
    printf 'third-party\tfile\t%s\t%s\t(Spec Kit, MIT)\n' "$top" "$top" >>"$cand"
  fi
done

# Secrets in history (gitleaks git over the branch).
# Secrets in history (gitleaks git over the branch). -m shows what each
# merge commit changed, too (Review 1 B1).
gl git "$repo" --log-opts "-m --end-of-options $branch --" --report-path "$tmp/gl-git.json"
gl_parse "$tmp/gl-git.json" history | while IFS="$(printf '\t')" read -r f l c; do
  printf 'secret\thistory\t%s\t%s@%s\tREDACTED\n' "$f" "$f" "$c"
done >>"$cand"

# Commit messages, oldest first (Review 1 B2 secrets; S4 paths).
gout "$tmp/messages" log --reverse --format='@@C %h%n%B' --end-of-options "$branch" --
gl stdin --report-path "$tmp/gl-msg.json" <"$tmp/messages"
gl_parse "$tmp/gl-msg.json" history | while IFS="$(printf '\t')" read -r f l c; do
  c=$(awk -v n="$l" 'NR <= n && /^@@C / { c = substr($0, 5) } END { print c }' "$tmp/messages")
  printf 'secret\thistory\t(message)\t(message)@%s\tREDACTED\n' "$c"
done >>"$cand"

# Own rules over history, oldest first: added lines and commit messages.
# -m: merge commits too (B1); --text: binary and -diff files too (S3).
gout "$tmp/patches" log --reverse -p -m --text --no-color --no-ext-diff --no-textconv --no-renames \
  --format='@@C %h' --end-of-options "$branch" --
awk '
    function scan(kind, re, s, path, m) {
      while (match(s, re)) {
        m = substr(s, RSTART, RLENGTH)
        print kind "\thistory\t" path "\t" path "@" c "\t" m
        s = substr(s, RSTART + RLENGTH)
      }
    }
    # File headers run from "diff --git" to the first hunk (Review 1 L1).
    /^@@C / { c = substr($0, 5); hdr = 0; next }
    /^diff --git / { hdr = 1; next }
    hdr && /^@@ / { hdr = 0; next }
    hdr && /^\+\+\+ / { p = substr($0, 5); sub(/^b\//, "", p); sub(/\t$/, "", p); next }
    hdr { next }
    /^\+/ { s = substr($0, 2); scan("email", ENVIRON["EMAIL_RE"], s, p); scan("path", ENVIRON["PATH_RE"], s, p) }
  ' "$tmp/patches" >>"$cand"
awk '
  /^@@C / { c = substr($0, 5); next }
  { s = $0
    while (match(s, ENVIRON["EMAIL_RE"])) {
      print "email\thistory\t(message)\t(message)@" c "\t" substr(s, RSTART, RLENGTH)
      s = substr(s, RSTART + RLENGTH)
    }
    s = $0
    while (match(s, ENVIRON["PATH_RE"])) {
      print "path\thistory\t(message)\t(message)@" c "\t" substr(s, RSTART, RLENGTH)
      s = substr(s, RSTART + RLENGTH)
    } }
' "$tmp/messages" >>"$cand"
# --no-renames: a file renamed into an artefact name counts (Review 1 L2).
gout "$tmp/added" log --reverse -m --no-renames --diff-filter=A --name-only --format='@@C %h' --end-of-options "$branch" --
awk '
    /^@@C / { c = substr($0, 5); next }
    NF && $0 ~ ENVIRON["ARTEFACT_RE"] { print "artefact\thistory\t" $0 "\t" $0 "@" c "\t-" }
  ' "$tmp/added" >>"$cand"

# --- Filter, redact, collapse, accept, print -------------------------------
counts=$tmp/counts
awk -F '\t' -v counts="$counts" '
  BEGIN { excl = ENVIRON["EMAIL_EXCL"] }
  NR == FNR { acc_kind[NR] = $1; acc_path[NR] = $2; nacc = NR; next }
  function accepted(kind, path,   i, a) {
    for (i = 1; i <= nacc; i++) {
      if (acc_kind[i] != kind) continue
      a = acc_path[i]
      if (a == path || (a ~ /\/$/ && index(path, a) == 1)) return 1
    }
    return 0
  }
  {
    kind = $1; where = $2; path = $3; loc = $4; m = $5
    if (kind == "email") {
      if (tolower(m) ~ excl) next
      at = index(m, "@"); m = substr(m, 1, 1) "…@" substr(m, at + 1)
    } else if (kind == "path") {
      name = m; sub(/^\/(Users|home)\//, "", name); sub(/\/$/, "", name)
      # Illustrative names, placeholders, and output already redacted by this check.
      if (name == "me" || name == "..." || name == "you" || name == "user" || name ~ /^[.<]/ || index(name, "…")) next
      base = m; sub(/[^\/]*\/?$/, "", base)
      m = base substr(name, 1, 1) "…/"
    }
    key = kind SUBSEP path
    if (where == "file") { filekey[key] = 1; if (seen[kind SUBSEP loc SUBSEP m]++) next }
    else { if ((key in filekey) || (key in histkey)) next; histkey[key] = 1 }
    status = accepted(kind, path) ? "accepted" : "open"
    if (status == "open") open++; else acc++
    printf "%-10s %-12s %-8s %-40s %s\n", status, kind, where, loc, m
  }
  END { print (open + 0) " " (acc + 0) > counts }
' "$accepted" "$cand"
read -r n_open n_acc <"$counts"

# Authors (R5, R6).
n_rewrite=0
gout "$tmp/addrs" log --format='%ae %ce' --end-of-options "$branch" --
if [ "$mode" = candidate ]; then
  awk '
    { a = tolower($1); b = tolower($2)
      if (a !~ /@users\.noreply\.github\.com$/ || b !~ /@users\.noreply\.github\.com$/) n++ }
    END { print n + 0 }' "$tmp/addrs" >"$tmp/authors"
  read -r n_rewrite <"$tmp/authors"
  if [ "$n_rewrite" -gt 0 ]; then
    ex=$(tr ' ' '\n' <"$tmp/addrs" | grep -viE '@users\.noreply\.github\.com$' | head -n 1 |
      awk '{ at = index($0, "@"); print substr($0, 1, 1) "…@" substr($0, at + 1) }')
    printf '%-10s %-12s %-8s %-40s %s\n' to-rewrite author history "$n_rewrite commits" "$ex"
  fi
else
  tr ' ' '\n' <"$tmp/addrs" | grep -vxF -- "$author" | sort | uniq -c | while read -r cnt addr; do
    ex=$(printf '%s\n' "$addr" | awk '{ at = index($0, "@"); print substr($0, 1, 1) "…@" substr($0, at + 1) }')
    printf '%-10s %-12s %-8s %-40s %s\n' open author history "$cnt uses" "$ex"
  done >"$tmp/mismatch"
  cat "$tmp/mismatch"
  n_open=$((n_open + $(grep -c . "$tmp/mismatch" || true)))
fi

echo "release-check: $n_open open, $n_acc accepted, $n_rewrite to rewrite"
[ "$n_open" -eq 0 ]

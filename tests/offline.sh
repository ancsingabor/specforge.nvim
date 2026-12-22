#!/bin/sh
# Run the Feature 001 (observer), Features 002–003 (reader), Feature 004
# (agents), Feature 005 (workspaces), Feature 006 (inbox), Feature 007
# (waiting agents and the continue policy), Feature 013 (SpecForge's own
# token counter), Feature 016 (sync: projects stay in sync across tabs) and
# Feature 017 (start_any: starting work on any feature), Feature 018
# (judge_rules: judge and rules correctness) and Feature 019 (readable:
# readable UI and in-app help) acceptance suites, and the
# Feature 011 release-tool suite (tests/release.sh, C1–C5), with network
# access denied (macOS sandbox-exec).
# Child editor sessions and git inherit the denial. The one exception is
# local Unix sockets, which the fake Herdr server of the agents, workspaces,
# inbox and waiting suites needs
# (research R11); internet access stays blocked, as the probe below checks.
# Exit status: nonzero if any suite fails, or 2 if the deny profile is not
# effective. The reader, waiting and usage suites use only the local fake
# provider command.
set -eu
cd "$(dirname "$0")/.."
profile='(version 1)(allow default)(deny network*)(allow network* (remote unix-socket))'

if sandbox-exec -p "$profile" /usr/bin/curl -sS -m 5 -o /dev/null https://example.com 2>/dev/null; then
  echo "offline: network-deny profile is NOT effective (probe connected); aborting" >&2
  exit 2
fi
echo "offline: network-deny profile active (probe connection failed as expected)"
# Feature 012 Review 1 S1: never reach a real herdr-core. Drop the variables
# that point SpecForge at one, and put a tripwire `hc` first on PATH: any
# call to it (rather than to a suite's fake) fails the run.
for v in $(env | sed -n 's/^\(HC_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done
unset XDG_RUNTIME_DIR
trip=$(mktemp -d "${TMPDIR:-/tmp}/specforge-offline-hc.XXXXXX")
trap 'rm -rf "$trip"' EXIT
printf '#!/bin/sh\necho "$*" >> "%s/calls"\nexit 97\n' "$trip" > "$trip/hc"
chmod +x "$trip/hc"
PATH="$trip:$PATH"
export PATH
status=0
sandbox-exec -p "$profile" nvim --headless --clean -l tests/observer.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/reader.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/agents.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/workspaces.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/inbox.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/waiting.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/usage.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/sync.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/start_any.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/judge_rules.lua || status=$?
# Feature 019: readable UI and help; U17–U20 start a second Neovim
# (tests/fixtures/judge_holder.lua) on the same isolated state folder.
sandbox-exec -p "$profile" nvim --headless --clean -l tests/readable.lua || status=$?
sandbox-exec -p "$profile" sh tests/release.sh || status=$?
if [ -s "$trip/calls" ]; then
  echo "offline: a suite ran the real hc (herdr-core):" >&2
  cat "$trip/calls" >&2
  status=1
fi
exit "$status"

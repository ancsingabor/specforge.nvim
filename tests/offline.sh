#!/bin/sh
# Run the Feature 001 (observer), Features 002–003 (reader), Feature 004
# (agents), Feature 005 (workspaces), Feature 006 (inbox) and Feature 007
# (waiting agents and the continue policy) acceptance suites, and the
# Feature 011 release-tool suite (tests/release.sh, C1–C5), with network
# access denied (macOS sandbox-exec).
# Child editor sessions and git inherit the denial. The one exception is
# local Unix sockets, which the fake Herdr server of the agents, workspaces,
# inbox and waiting suites needs
# (research R11); internet access stays blocked, as the probe below checks.
# Exit status: nonzero if any suite fails, or 2 if the deny profile is not
# effective. The reader and waiting suites use only the local fake provider
# command.
set -eu
cd "$(dirname "$0")/.."
profile='(version 1)(allow default)(deny network*)(allow network* (remote unix-socket))'

if sandbox-exec -p "$profile" /usr/bin/curl -sS -m 5 -o /dev/null https://example.com 2>/dev/null; then
  echo "offline: network-deny profile is NOT effective (probe connected); aborting" >&2
  exit 2
fi
echo "offline: network-deny profile active (probe connection failed as expected)"
status=0
sandbox-exec -p "$profile" nvim --headless --clean -l tests/observer.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/reader.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/agents.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/workspaces.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/inbox.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/waiting.lua || status=$?
sandbox-exec -p "$profile" sh tests/release.sh || status=$?
exit "$status"

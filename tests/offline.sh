#!/bin/sh
# Run the Feature 001 and Features 002–003 acceptance suites with all network access denied
# (macOS sandbox-exec). Child editor sessions and git inherit the denial.
# Exit status: nonzero if either suite fails, or 2 if the deny profile is not
# effective. The reader suite uses only the local fake provider command.
set -eu
cd "$(dirname "$0")/.."
profile='(version 1)(allow default)(deny network*)'

if sandbox-exec -p "$profile" /usr/bin/curl -sS -m 5 -o /dev/null https://example.com 2>/dev/null; then
  echo "offline: network-deny profile is NOT effective (probe connected); aborting" >&2
  exit 2
fi
echo "offline: network-deny profile active (probe connection failed as expected)"
status=0
sandbox-exec -p "$profile" nvim --headless --clean -l tests/observer.lua || status=$?
sandbox-exec -p "$profile" nvim --headless --clean -l tests/reader.lua || status=$?
exit "$status"

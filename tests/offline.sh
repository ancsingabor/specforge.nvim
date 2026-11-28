#!/bin/sh
# Run the Feature 001 acceptance suite with all network access denied
# (macOS sandbox-exec). Child editor sessions and git inherit the denial.
# Exit status: suite status, or 2 if the deny profile is not effective.
set -eu
cd "$(dirname "$0")/.."
profile='(version 1)(allow default)(deny network*)'

if sandbox-exec -p "$profile" /usr/bin/curl -sS -m 5 -o /dev/null https://example.com 2>/dev/null; then
  echo "offline: network-deny profile is NOT effective (probe connected); aborting" >&2
  exit 2
fi
echo "offline: network-deny profile active (probe connection failed as expected)"
exec sandbox-exec -p "$profile" nvim --headless --clean -l tests/observer.lua

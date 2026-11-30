#!/bin/sh
# Q-live: check the Herdr contract (specs/004-herdr-agent-observer/contracts/
# herdr.md) against the installed Herdr. Starts a headless `herdr server`
# under a temporary HOME, so the maintainer's own session is never touched,
# runs tests/herdr_live.lua against it, and stops it again, also on failure.
# Run after every Herdr upgrade. Skipped when herdr is not installed.
set -eu
cd "$(dirname "$0")/.."

if ! command -v herdr >/dev/null 2>&1; then
  echo "herdr_live: herdr not installed; skipped"
  exit 0
fi

tmp=$(mktemp -d /tmp/sfl-XXXXXX) # short: Unix socket paths are limited
home="$tmp/home"
mkdir -p "$home"
sock="$home/.config/herdr/herdr.sock"

# Forget the session this script may run in, then isolate every location.
for v in $(env | sed -n 's/^\(HERDR_[A-Za-z0-9_]*\)=.*/\1/p'); do
  unset "$v"
done
export HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" HERDR_SOCKET_PATH="$sock"

pid=""
cleanup() {
  herdr server stop >/dev/null 2>&1 || true
  if [ -n "$pid" ]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

herdr server >"$tmp/server.log" 2>&1 &
pid=$!
i=0
while [ ! -S "$sock" ]; do
  i=$((i + 1))
  if [ "$i" -gt 50 ]; then
    echo "herdr_live: FAIL: no socket at $sock after 5 s" >&2
    cat "$tmp/server.log" >&2 || true
    exit 1
  fi
  sleep 0.1
done

LIVE_TMP="$tmp" nvim --headless --clean -l tests/herdr_live.lua

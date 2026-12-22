#!/bin/sh
# Q-live: check the Herdr contract (specs/004-herdr-agent-observer/contracts/
# herdr.md) against the installed Herdr. Starts a headless `herdr server`
# under a temporary HOME, so the maintainer's own session is never touched,
# runs tests/herdr_live.lua against it, and stops it again, also on failure.
# Run after every Herdr or herdr-core upgrade. Skipped when herdr is not
# installed; Q-live-012 is skipped when hc is not installed.
# Q-live-014 links herdr-plugin/ under the temporary HOME, so only its
# plugins.json and config.toml are touched, and restarts the isolated server
# once; the cleanup's `herdr server stop` stops the restarted one too.
# Q-live-015 (Feature 015) runs inside Q-live-014, on the restarted server.
# Q-live-016 (Feature 016) checks herdr.refresh() on the headless server; Q4
# (Feature 016) runs inside Q-live-014 and checks that showing a SpecForge
# tab again gives its Neovim FocusGained (an init.lua in the isolated
# XDG_CONFIG_HOME records it).
# Q-live-017 (Feature 017) checks the first pane decision of A on the
# headless server and prints what agent.start does with typed text.
# Q-live-019 (Feature 019) checks tab numbers and labels in the snapshot,
# before and after `herdr tab rename`, on the headless server.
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

# Feature 012 (Q-live-012): herdr-core under its own session and runtime
# folder. Any hc call starts a core, so the cleanup stops it only when its
# socket exists.
for v in $(env | sed -n 's/^\(HC_[A-Za-z0-9_]*\)=.*/\1/p'); do
  unset "$v"
done
export HC_SESSION=sfq012 XDG_RUNTIME_DIR="$tmp/run"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
live_hc=0
if command -v hc >/dev/null 2>&1; then
  live_hc=1
fi

pid=""
cleanup() {
  if [ "$live_hc" = 1 ] && [ -S "$XDG_RUNTIME_DIR/herdr-core/sfq012.sock" ]; then
    hc server stop >/dev/null 2>&1 || true
  fi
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

LIVE_TMP="$tmp" LIVE_HC="$live_hc" nvim --headless --clean -l tests/herdr_live.lua

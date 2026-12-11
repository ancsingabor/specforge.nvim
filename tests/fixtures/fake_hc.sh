#!/bin/sh
# Stand-in for herdr-core's `hc` (Feature 012 tests). Prints fixture JSON
# from $FAKE_HC_DIR and records every call, one line of arguments each, in
# $FAKE_HC_DIR/calls.log, and the HC_SOCKET it was given in socket.log. It never starts or reaches a real core.
#   ls --json        -> $FAKE_HC_DIR/ls.json
#   get <t> --json   -> $FAKE_HC_DIR/get-<t>.json, or exit 3 when missing
#   anything else    -> exit 2
dir=${FAKE_HC_DIR:?FAKE_HC_DIR is not set}
printf '%s\n' "$*" >> "$dir/calls.log"
printf '%s\n' "${HC_SOCKET-}" >> "$dir/socket.log"
case "$1" in
  ls)
    [ "$2" = "--json" ] || exit 2
    cat "$dir/ls.json"
    ;;
  get)
    [ "$3" = "--json" ] || exit 2
    f="$dir/get-$2.json"
    [ -f "$f" ] || exit 3
    cat "$f"
    ;;
  *)
    exit 2
    ;;
esac

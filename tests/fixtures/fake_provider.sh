#!/bin/sh
# Scripted provider for tests/reader.lua. It never contacts a model.
# Reads the prompt on stdin and appends the request, its working directory
# and its arguments to $SPECFORGE_FAKE_LOG. The request kind (BRIEF when the
# prompt asks for a "brief of one" file, otherwise EXPLAIN) selects
# SPECFORGE_FAKE_<KIND>_MODE / _REPLY, falling back to SPECFORGE_FAKE_MODE /
# SPECFORGE_FAKE_REPLY.
#   reply          print the canned JSON file
#   wrapped        print it inside the claude wrapper (structured_output)
#   wrapped_error  print a claude wrapper with is_error true
#   fail           write to stderr (with control characters) and exit 7
#   sleep          sleep $SPECFORGE_FAKE_SLEEP seconds (past a timeout)
#   slow           sleep, then reply
#   garbage        print text that is not JSON
#   control        print an explanation whose strings hold control characters
#   limit, auth, toolong, offline
#                  print a claude wrapper with is_error true and the matching
#                  error text (usage limit, invalid API key, prompt too long,
#                  host not found), then exit 1
input=$(cat)
log=${SPECFORGE_FAKE_LOG:-/dev/null}
case "$input" in
  *'brief of one'*) kind=BRIEF ;;
  *) kind=EXPLAIN ;;
esac
eval "mode=\${SPECFORGE_FAKE_${kind}_MODE:-\${SPECFORGE_FAKE_MODE:-reply}}"
eval "reply=\${SPECFORGE_FAKE_${kind}_REPLY:-\${SPECFORGE_FAKE_REPLY:-}}"
{
  printf '=== request\n'
  printf 'kind: %s\n' "$kind"
  printf 'cwd: %s\n' "$(pwd -P)"
  printf 'cwd_entries: %s\n' "$(ls -A | wc -l | tr -d ' ')"
  printf 'argc: %s\n' "$#"
  for a in "$@"; do printf 'arg: %s\n' "$a"; done
  printf -- '--- stdin\n%s\n--- end\n' "$input"
} >> "$log"
wrapper_error() {
  printf '{"type":"result","subtype":"success","is_error":true,"result":"%s"}\n' "$1"
  exit 1
}
case "$mode" in
  reply) cat "$reply" ;;
  wrapped)
    printf '{"type":"result","subtype":"success","is_error":false,"result":"","structured_output":'
    cat "$reply"
    printf '}\n' ;;
  wrapped_error) printf '{"type":"result","subtype":"error","is_error":true,"result":"model refused"}\n' ;;
  fail) printf 'boom:\033[31m provider exploded\007\n' >&2; exit 7 ;;
  sleep) exec sleep "${SPECFORGE_FAKE_SLEEP:-5}" ;;
  slow) sleep "${SPECFORGE_FAKE_SLEEP:-1}"; cat "$reply" ;;
  garbage) echo 'this is not json' ;;
  control) printf '{"meaning":"bad\033[31m red\007 text","equivalent":"ok\001x","undetermined":false}\n' ;;
  limit) wrapper_error 'Claude AI usage limit reached|1764432000' ;;
  auth) wrapper_error 'Invalid API key · Please run /login' ;;
  toolong) wrapper_error 'Prompt is too long' ;;
  offline) wrapper_error 'API Error: getaddrinfo ENOTFOUND api.anthropic.com' ;;
  *) echo "unknown mode $mode" >&2; exit 2 ;;
esac

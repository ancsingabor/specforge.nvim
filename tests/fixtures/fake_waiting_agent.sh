#!/bin/sh
# Fake agent for Q-live-007 (tests/herdr_live.lua). Run inside a pane of an
# isolated Herdr server: it reports itself working, prints a conversational
# question and reports idle (a finished turn that asks something), reads one
# line, prints what it got, works for a second, reports idle again and
# lingers so the screen can be read. It never contacts a model.
report() {
  herdr pane report-agent "$HERDR_PANE_ID" --source sfprobe --agent fakeagent --state "$1" >/dev/null 2>&1
}
report working
printf 'I finished the implementation. Should I start with the tests?\n> '
report idle
read -r reply
printf 'GOT:[%s]\n' "$reply"
report working
sleep 1
report idle
sleep 30

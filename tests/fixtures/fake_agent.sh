#!/bin/sh
# Line-reading fake agent for Q-live-006 (tests/herdr_live.lua). Run inside
# a pane of an isolated Herdr server: it reports itself working and then
# blocked through Herdr's CLI, asks a y/n question, reads one line, prints
# what it got, reports idle and lingers so the screen can be read.
# It never contacts a model.
report() {
  herdr pane report-agent "$HERDR_PANE_ID" --source sfprobe --agent fakeagent --state "$1" >/dev/null 2>&1
}
report working
report blocked
printf 'Do you want to proceed? [y/n]\n> '
read -r answer
printf 'GOT:[%s]\n' "$answer"
report idle
sleep 30

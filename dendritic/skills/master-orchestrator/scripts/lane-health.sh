#!/usr/bin/env bash
# Lane health check. Reads each spawned pane, reports a stuck or idle lane.
# Use: lane-health.sh [session ...]
set -uo pipefail

STUCK_MIN=${STUCK_MIN:-5}
NOW=$(date +%s)
out=()

if [ "$#" -eq 0 ]; then
  mapfile -t sessions < <(tmux list-sessions -F '#{session_name}' 2>/dev/null | rg '^(lane|ev|peer|sim|cr|cap)-')
else
  sessions=("$@")
fi

for s in "${sessions[@]}"; do
  last=$(tmux display-message -p -t "$s" '#{session_activity}' 2>/dev/null) || continue
  idle_min=$(( (NOW - last) / 60 ))
  pane=$(tmux capture-pane -p -t "$s" -S -40 2>/dev/null)
  tail_txt=$(printf '%s' "$pane" | tail -6 | tr -s ' \n' ' ' | cut -c1-140)
  flag=ok
  if printf '%s' "$pane" | rg -q 'Working'; then
    flag=busy
  elif printf '%s' "$pane" | rg -q 'NORMAL$|ready ·'; then
    flag=IDLE_PROMPT
  elif [ "$idle_min" -ge "$STUCK_MIN" ]; then
    flag=STUCK
  fi
  printf '%s %s idle=%sm | %s\n' "$flag" "$s" "$idle_min" "$tail_txt"
done

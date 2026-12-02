#!/usr/bin/env bash
# Read the long commands a lane runs, and the age of each.
# Use: lane-stall.sh <tmux-session> [worktree-path]
set -uo pipefail

session=${1:?usage: lane-stall.sh <tmux-session> [worktree-path]}
worktree=${2:-}

echo "== pane rows for $session"
tmux capture-pane -p -t "$session" -S -120 2>/dev/null \
  | rg -N '^\s*\$ |timeout |sleep |tail -f|pkill|simctl|xcodebuild|pnpm install|expo ' \
  | tail -20

if [ -n "$worktree" ]; then
  echo "== processes under $worktree, oldest first"
  ps -eo etimes,pid,args --no-headers \
    | rg -F "$worktree" \
    | rg -v 'rg -F|ps -eo|lane-stall' \
    | sort -rn \
    | awk '{ s=$1; printf "%02d:%02d:%02d  %s  ", s/3600, (s%3600)/60, s%60, $2; $1=""; $2=""; print substr($0,3,110) }' \
    | head -10
  echo "== duplicate dev stacks (same worktree, two supervisors means a stale run)"
  ps -eo args --no-headers | rg -F "$worktree" | rg -c 'scripts/sandbox/supervisor.ts' || true
fi

echo "== note"
echo "A command past 2 minutes needs a reason. A sleep or a poll loop needs a bound. A pane at the prompt with work left is a park."

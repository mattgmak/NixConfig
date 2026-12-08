#!/usr/bin/env bash
# One health tick. Sleeps, then prints the lane report and exits.
# The wake-up message starts the next tick, so the timer bumps the orchestrator.
# A lock makes a second tick exit at once, so the orchestrator cannot dupe it.
set -uo pipefail

here="$(dirname "$0")"
project="$(bash "$here/project-detect.sh" 2>/dev/null || echo mono)"
lock="${TMPDIR:-/tmp}/agent-tmp/${project}/lane-health-tick.lock"

mkdir -p "$(dirname "$lock")"
exec 9>"$lock"
if ! flock -n 9; then
  echo "lane-health-tick already running (lock $lock) — start none"
  exit 0
fi

sleep "${HEALTH_INTERVAL:-180}"
exec bash "$here/lane-health.sh"

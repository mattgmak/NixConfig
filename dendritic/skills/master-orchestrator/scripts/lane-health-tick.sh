#!/usr/bin/env bash
# One health tick. Sleeps, then prints the lane report and exits.
# The wake-up message starts the next tick, so the timer bumps the orchestrator.
sleep "${HEALTH_INTERVAL:-180}"
exec bash "$(dirname "$0")/lane-health.sh"

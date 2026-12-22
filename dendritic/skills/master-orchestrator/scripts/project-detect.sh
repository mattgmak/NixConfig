#!/usr/bin/env bash
# Print the project key for the current checkout: tcm, mono, or twc-mind.
#
# Order:
#   1. MASTER_ORCHESTRATOR_PROJECT, when set
#   2. the origin remote url
#   3. the checkout path
#
# Usage:
#   project-detect.sh            print the key
#   project-detect.sh --profile  print the profile file path
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

detect() {
  if [ -n "${MASTER_ORCHESTRATOR_PROJECT:-}" ]; then
    printf '%s\n' "$MASTER_ORCHESTRATOR_PROJECT"
    return 0
  fi

  local url
  url=$(git remote get-url origin 2>/dev/null || true)
  case "$url" in
    *DrPOM-Medical/mono*) printf 'mono\n'; return 0 ;;
    *DrPOM-Medical/twc-mind*) printf 'twc-mind\n'; return 0 ;;
    *DrPOM-Medical/tcm*) printf 'tcm\n'; return 0 ;;
  esac

  local here
  here=$(pwd -P)
  case "$here" in
    /home/agent/drpom/mono/*) printf 'mono\n'; return 0 ;;
    /home/agent/drpom/twc-mind/*) printf 'twc-mind\n'; return 0 ;;
    /home/agent/drpom/tcm/*) printf 'tcm\n'; return 0 ;;
  esac

  echo "FAIL: no project matched. Set MASTER_ORCHESTRATOR_PROJECT to tcm, mono, or twc-mind." >&2
  return 1
}

key=$(detect) || exit 1

case "${1:-}" in
  "") printf '%s\n' "$key" ;;
  --profile) printf '%s\n' "$SKILL_DIR/reference/projects/$key.md" ;;
  *)
    echo "usage: project-detect.sh [--profile]" >&2
    exit 2
    ;;
esac

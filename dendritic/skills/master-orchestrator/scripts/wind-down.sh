#!/usr/bin/env bash
# Find leftover dev children from finished lanes, and close the orphans.
#
# Usage:
#   wind-down.sh          report only
#   wind-down.sh kill     close: dev procs whose worktree is gone, or whose
#                         owner is a lane-* / sandbox-dev shell pane; idle
#                         lane-* / sandbox-dev tmux sessions; tunnels with no
#                         listening port
#
# Report only: a live lane, an attached user session, a process owned by a
# non-shell user pane, a tunnel on a listening port, a container.
set -uo pipefail

mode=${1:-report}
if [ "$mode" != report ] && [ "$mode" != kill ]; then
  echo "usage: wind-down.sh [report|kill]" >&2
  exit 2
fi

DEV_RE='expo start|dev-mock\.ts|supervisor\.ts|convex-local-backend|next dev|next-server|metro8\.log|emulator -avd|expo-cli'

root_of() {
  printf '%s\n' "$1" | grep -oE '(^| )/(home|Users)/[^ ]*/(mono|tcm)(\.[^/ ]+)?' | head -1 | tr -d ' '
}

# Worktree root of a pid: its command line, its cwd, or its parent's root
# when the cwd is a sandbox store under /tmp.
proc_root() {
  local pid=$1 depth=${2:-0} args cwd ppid root
  args=$(ps -o args= -p "$pid" 2>/dev/null || true)
  root=$(root_of "$args")
  [ -n "$root" ] && { printf '%s\n' "$root"; return; }
  cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null || true)
  root=$(printf '%s\n' "$cwd" | grep -oE '^/(home|Users)/[^ ]*/(mono|tcm)(\.[^/ ]+)?' | head -1 || true)
  [ -n "$root" ] && { printf '%s\n' "$root"; return; }
  if [ "$depth" -lt 4 ] && printf '%s' "$cwd" | rg -q '^/tmp/(tcm|mono)-sandbox-'; then
    ppid=$(awk '/^PPid/{print $2}' "/proc/$pid/status" 2>/dev/null || true)
    [ -n "$ppid" ] && [ "$ppid" != 1 ] && proc_root "$ppid" $((depth + 1))
  fi
}

# First matching tmux pane under a worktree root: "<session> <command>".
pane_for() {
  tmux list-panes -a -F '#{session_name} #{pane_current_command} #{pane_current_path}' 2>/dev/null \
    | awk -v r="$1" 'index($3, r)==1 {print $1, $2; exit}'
}

kill_pids=()
echo "== dev processes"
while IFS= read -r line; do
  pid=$(printf '%s' "$line" | awk '{print $1}')
  args=$(printf '%s' "$line" | cut -d' ' -f2-)
  root=$(proc_root "$pid")
  if [ -n "$root" ] && [ ! -e "$root" ]; then
    printf '%-14s %s  %s\n' orphan "$pid" "${args:0:100}"
    kill_pids+=("$pid")
    continue
  fi
  if [ -z "$root" ]; then
    printf '%-14s %s  %s\n' unowned "$pid" "${args:0:100}"
    continue
  fi
  read -r owner cmd <<<"$(pane_for "$root")"
  if [ -z "$owner" ]; then
    printf '%-14s %s  root=%s\n' detached "$pid" "$root"
    continue
  fi
  case "$owner:$cmd" in
    lane-*:bash|lane-*:zsh|lane-*:sh|sandbox-dev:bash|sandbox-dev:zsh|sandbox-dev:sh)
      printf '%-14s %s  root=%s owner=%s\n' stale-lane "$pid" "$root" "$owner"
      kill_pids+=("$pid")
      ;;
    *)
      printf '%-14s %s  root=%s owner=%s\n' live "$pid" "$root" "$owner"
      ;;
  esac
done < <(ps -eo pid,args --no-headers | rg -N "$DEV_RE" | rg -v '(^| )rg -N|wind-down\.sh|ps -eo' || true)

echo "== zombie processes"
ps -eo pid,ppid,stat,args --no-headers | awk '$3 ~ /^Z/ {print "zombie " $0}' || true

echo "== listeners"
ss -ltnp 2>/dev/null | rg ':(3000|8081|809[0-9]|3210|3211|3212)\b' || echo "none"

echo "== tmux"
idle_sessions=()
while IFS= read -r s; do
  [ -z "$s" ] && continue
  cmd=$(tmux list-panes -t "$s" -F '#{pane_current_command}' 2>/dev/null | head -1)
  att=$(tmux list-sessions -F '#{session_name} #{session_attached}' 2>/dev/null | awk -v s="$s" '$1==s {print $2}')
  case "$s:$cmd:$att" in
    lane-*:bash:0|lane-*:zsh:0|lane-*:sh:0|sandbox-dev:bash:0|sandbox-dev:zsh:0|sandbox-dev:sh:0)
      printf 'idle-session   %s\n' "$s"
      idle_sessions+=("$s")
      ;;
    *)
      printf 'session        %s  cmd=%s attached=%s\n' "$s" "${cmd:-?}" "${att:-?}"
      ;;
  esac
done < <(tmux ls -F '#{session_name}' 2>/dev/null || true)

echo "== tailscale serve"
stale_tunnels=()
while read -r port; do
  [ -z "$port" ] && continue
  if ss -ltn 2>/dev/null | rg -q ":$port\b"; then
    printf 'live-tunnel    %s\n' "$port"
  else
    printf 'stale-tunnel   %s\n' "$port"
    stale_tunnels+=("$port")
  fi
done < <(tailscale serve status 2>/dev/null | grep -v 'svc:' | grep -oE 'https://[^: ]+:([0-9]+)' | grep -oE '[0-9]+$' | sort -u || true)

echo "== containers"
if command -v podman >/dev/null 2>&1; then
  podman ps --format '{{.Names}} {{.Status}}' 2>/dev/null || true
fi

if [ "$mode" != kill ]; then
  echo "== report only"
  echo "Run 'wind-down.sh kill' to close orphans, idle lane sessions, and stale tunnels."
  exit 0
fi

echo "== kill"
for p in "${kill_pids[@]:-}"; do
  [ -n "$p" ] || continue
  kill -TERM "$p" 2>/dev/null && echo "killed proc $p"
done
for s in "${idle_sessions[@]:-}"; do
  [ -n "$s" ] || continue
  tmux kill-session -t "$s" 2>/dev/null && echo "killed session $s"
done
for port in "${stale_tunnels[@]:-}"; do
  [ -n "$port" ] || continue
  tailscale serve --https="$port" off 2>/dev/null && echo "removed tunnel $port"
done

#!/usr/bin/env bash
# wt-session.sh <branch> [--note TEXT] [--brief FILE] [--fresh]
#
# One NixConfig worktree -> one tmux session, fixed layout:
#   window "work":  LEFT  pi-local on main, pre-prompted with the work brief
#                   RIGHT TOP  lazygit with cwd $WT
#                   RIGHT BOT  prefilled (not run) approve-and-deploy gate with cwd $WT
# Session name: wt-<branch>. Reuses an existing session unless --fresh.
#
# EDIT RULE: changes to this script need owner approval. It lives in the
# NixConfig repo, so edit it on a worktree branch and let the owner approve
# like any other NixConfig change. Do not edit it in place from a worker.
set -euo pipefail
export TMUX_TMPDIR="${TMUX_TMPDIR:-/run/user/1000}"

BR=${1:?usage: wt-session.sh <branch> [--note TEXT] [--brief FILE] [--fresh]}
shift
FRESH=0 NOTE="" BRIEF=""
while [ $# -gt 0 ]; do
  case "$1" in
    --fresh) FRESH=1 ;;
    --note) NOTE=${2:-}; shift ;;
    --brief) BRIEF=${2:-}; shift ;;
    *) echo "wt-session: unknown arg $1" >&2; exit 2 ;;
  esac
  shift
done

REPO=/home/agent/NixConfig
WT="$REPO.$BR"
S="wt-$(printf '%s' "$BR" | tr -c 'A-Za-z0-9_-' '-')"
SCRATCH=/home/agent/hermes/.hermes/cache/scratch
BRIEF_FILE="$SCRATCH/wt-brief-$BR.md"

[ -d "$WT" ] || { echo "wt-session: worktree $WT missing; run: wt -C $REPO switch $BR" >&2; exit 1; }
mkdir -p "$SCRATCH"

{
  echo "# Work brief: $BR"
  echo
  echo "- Worktree: $WT"
  echo "- Repo main: $REPO"
  echo "- Pi cwd: $REPO; use absolute paths / git -C $WT for worktree access."
  echo "- Deploy gate (bottom-right pane, prefilled): cd $WT && scripts/approve-and-deploy.sh $BR --hosts ramsay --caller <pi pane id>"
  [ -n "$NOTE" ] && { echo; echo "## Note"; echo; echo "$NOTE"; }
  if [ -n "$BRIEF" ] && [ -f "$BRIEF" ]; then echo; cat "$BRIEF"; fi
  echo; echo "## Commits vs origin/main"; git -C "$WT" log --oneline origin/main..HEAD | sed 's/^/- /'
  echo
  echo "Finish per the nixconfig-worktree skill: commit and leave the branch"
  echo "HERE FOR OWNER REVIEW (do not merge to main or push without the owner);"
  echo "leave the gate command prefilled and UNRUN; notify @hermes with the"
  echo "branch and what the owner must review/approve."
} > "$BRIEF_FILE"

# tmux zsh-start race: input sent before readline attaches is lost. Probe for
# readiness with an echo test, then type with retry until the pane echoes it.
tm_ready() {
  local i
  for i in $(seq 1 15); do
    tmux send-keys -t "$1" -l '#wtready'; sleep 0.2
    tmux capture-pane -p -t "$1" 2>/dev/null | grep -q wtready && { tmux send-keys -t "$1" C-u; return 0; }
    sleep 0.2
  done
  tmux send-keys -t "$1" C-u; return 1
}
tm_fill() { # pane text
  tm_ready "$1"
  local i probe
  probe=$(printf '%s' "$2" | cut -c1-40)
  for i in $(seq 1 8); do
    tmux send-keys -t "$1" C-u; tmux send-keys -t "$1" -l "$2"; sleep 0.2
    tmux capture-pane -p -t "$1" 2>/dev/null | grep -qF "$probe" && { tmux send-keys -t "$1" C-l; return 0; }
  done
  tmux send-keys -t "$1" C-l; return 1
}

if tmux has-session -t "$S" 2>/dev/null; then
  [ "$FRESH" = 1 ] || { echo "wt-session: $S exists; --fresh to replace"; exit 0; }
  tmux kill-session -t "$S"
fi

COLS=220 ROWS=50
tmux new-session -d -s "$S" -c "$REPO" -n work -x "$COLS" -y "$ROWS"
# LEFT: pi-local on $REPO, pre-prompted from the brief (pane-base-index=1: pi=1, lg=2, gate=3)
tm_fill "$S:work.1" "pi-local \"\$(cat $BRIEF_FILE)\""
tmux send-keys -t "$S:work.1" Enter
tmux select-pane -t "$S:work.1" -T "pi:$BR" 2>/dev/null || true
# RIGHT: top lazygit, bottom prefilled gate
tmux split-window -h -t "$S" -c "$WT" -l $((COLS / 2)) zsh
tmux select-pane -t "$S:work.2" -T "lg:$BR" 2>/dev/null || true
tm_fill "$S:work.2" "cd $WT && lazygit"
tmux send-keys -t "$S:work.2" Enter
tmux split-window -v -t "$S:work.2" -c "$WT" -l 12 zsh
tmux select-pane -t "$S:work.3" -T "GATE:$BR" 2>/dev/null || true
PI_PANE=$(tmux display-message -p -t "$S:work.1" '#{pane_id}')
tm_fill "$S:work.3" "cd \"$WT\" && scripts/approve-and-deploy.sh $BR --hosts ramsay --caller $PI_PANE"
# geometry: gate ~12 rows, lazygit gets the rest of the right column
tmux resize-pane -t "$S:work.3" -v -y 12 2>/dev/null || true
tmux resize-pane -t "$S:work.2" -v -y $((ROWS - 14)) 2>/dev/null || true

echo "wt-session: $S ready (pi brief: $BRIEF_FILE; gate prefilled, not run)"
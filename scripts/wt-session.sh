#!/usr/bin/env bash
# wt-session.sh <branch> [--note TEXT] [--brief FILE] [--fresh]
#
# One NixConfig worktree -> one tmux session, fixed layout:
#   window "work":  LEFT  pi-local interactive, pre-prompted with the work brief
#                   RIGHT TOP  lazygit on the worktree
#                   RIGHT BOT  prefilled (not run) approve-and-deploy gate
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
  echo "- Deploy gate (bottom-right pane, prefilled): sudo bash $WT/scripts/approve-and-deploy.sh $BR --hosts ramsay"
  [ -n "$NOTE" ] && { echo; echo "## Note"; echo; echo "$NOTE"; }
  if [ -n "$BRIEF" ] && [ -f "$BRIEF" ]; then echo; cat "$BRIEF"; fi
  echo; echo "## Commits vs origin/main"; git -C "$WT" log --oneline origin/main..HEAD | sed 's/^/- /'
  echo
  echo "Finish per the nixconfig-worktree skill: commit and leave the branch"
  echo "HERE FOR OWNER REVIEW (do not merge to main or push without the owner);"
  echo "leave the gate command prefilled and UNRUN; notify @hermes with the"
  echo "branch and what the owner must review/approve."
} > "$BRIEF_FILE"

if tmux has-session -t "$S" 2>/dev/null; then
  [ "$FRESH" = 1 ] || { echo "wt-session: $S exists; --fresh to replace"; exit 0; }
  tmux kill-session -t "$S"
fi

COLS=220 ROWS=50
tmux new-session -d -s "$S" -c "$WT" -n work -x "$COLS" -y "$ROWS"
# LEFT: pi-local pre-prompted from the brief (pane-base-index=1: pi=1, lg=2, gate=3)
tmux send-keys -t "$S" "pi-local \"\$(cat $BRIEF_FILE)\"" Enter
tmux select-pane -t "$S:work.1" -T "pi:$BR" 2>/dev/null || true
# RIGHT: top lazygit, bottom prefilled gate
tmux split-window -h -t "$S" -c "$WT" -l $((COLS / 2)) lazygit -p "$WT"
tmux select-pane -t "$S:work.2" -T "lg:$BR" 2>/dev/null || true
tmux split-window -v -t "$S:work.2" -c "$WT" -l 12 zsh
tmux select-pane -t "$S:work.3" -T "GATE:$BR" 2>/dev/null || true
tmux send-keys -t "$S:work.3" "sudo bash $WT/scripts/approve-and-deploy.sh $BR --hosts ramsay"
# geometry: gate ~12 rows, lazygit gets the rest of the right column
tmux resize-pane -t "$S:work.3" -v -y 12 2>/dev/null || true
tmux resize-pane -t "$S:work.2" -v -y $((ROWS - 14)) 2>/dev/null || true

echo "wt-session: $S ready (pi brief: $BRIEF_FILE; gate prefilled, not run)"
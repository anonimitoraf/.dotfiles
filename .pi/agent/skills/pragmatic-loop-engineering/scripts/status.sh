#!/usr/bin/env bash
# One screen of "what is this run doing".
#
#   status.sh <slug> [--repo <path>]
#
# Reads the run's own state — no network, no model, no guessing. Safe to run while the loop is
# working: it never writes except to read an exit code.
set -uo pipefail

SLUG=${1:?usage: status.sh <slug> [--repo PATH]}
REPO=$(pwd)
shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

LOOP="$REPO/.pi/pragmatic-loop-engineering"

# Find the worktree the run is using, then read state from *there* — the run writes its state
# inside the worktree, not in the repo it was started from.
WT=$(git -C "$REPO" worktree list --porcelain 2>/dev/null \
     | awk -v b="branch refs/heads/loop/$SLUG" '$1=="worktree"{w=$2} $0==b{print w}' | head -1)
[ -n "$WT" ] || WT="$REPO"
[ -d "$WT/.pi/pragmatic-loop-engineering/state" ] && LOOP="$WT/.pi/pragmatic-loop-engineering"

STATE="$LOOP/state"
SESSION=$(cat "$STATE/session.name" 2>/dev/null || echo "pl-$SLUG")
START=$(cat "$STATE/start.sha" 2>/dev/null || echo "")

echo "run        $SLUG"
echo "worktree   $WT"
[ -n "$START" ] && echo "start      $(git -C "$WT" rev-parse --short "$START" 2>/dev/null || echo "$START")"
echo "head       $(git -C "$WT" rev-parse --short HEAD 2>/dev/null || echo '?') ($(git -C "$WT" rev-list --count "${START:-HEAD}"..HEAD 2>/dev/null || echo '?') commit(s) since start)"
echo

echo "stages"
if command -v tmux >/dev/null 2>&1 && tmux has-session -t "$SESSION" 2>/dev/null; then
  tmux list-windows -t "$SESSION" -F '  #{window_index} #{window_name}  #{?window_active,(active),} #{pane_dead_string}' 2>/dev/null
  echo
  for f in "$STATE"/*.exit; do
    [ -e "$f" ] || continue
    printf '  %-14s exit %s\n' "$(basename "$f" .exit)" "$(cat "$f")"
  done
else
  echo "  no tmux session '$SESSION' running"
  for f in "$STATE"/*.exit; do
    [ -e "$f" ] || continue
    printf '  %-14s exit %s (finished)\n' "$(basename "$f" .exit)" "$(cat "$f")"
  done
fi
echo

echo "rounds"
found=0
for f in $(ls -1 "$LOOP/findings/"*.json 2>/dev/null \
           | grep -vE '\.(fix|defect|test-integrity|preflight)\.json$' | sort -V); do
  found=1
  read -r b m n < <("$(dirname "$0")/nitpicks.sh" --count "$f" 2>/dev/null || echo "? ? ?")
  printf '  round %-2s  %s blocker, %s major, %s nit\n' "$(basename "$f" .json)" "$b" "$m" "$n"
done
[ "$found" -eq 0 ] && echo "  none yet"
echo

echo "evidence"
if [ -n "$START" ]; then
  SHA=$(git -C "$WT" rev-parse HEAD 2>/dev/null)
  if [ -d "$LOOP/runs/$SHA" ]; then
    echo "  captured for HEAD: runs/$(basename "$SHA")"
    sed 's/^/    /' "$LOOP/runs/$SHA/status.tsv" 2>/dev/null
  else
    echo "  not captured for ${SHA:0:8} yet (stage 9)"
  fi
fi
echo

echo "watch"
echo "  tmux attach -t $SESSION"
echo "  tmux capture-pane -pt $SESSION:<stage> -S -200"
echo "  tail -f $LOOP/logs/<stage>.log          # live stream, as the pane shows it"
echo "  cat     $LOOP/logs/<stage>.answer.md    # that stage's final answer"

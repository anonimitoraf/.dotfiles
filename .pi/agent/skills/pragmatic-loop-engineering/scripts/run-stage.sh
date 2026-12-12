#!/usr/bin/env bash
# One stage of the loop, run inside its own tmux window.
#
#   run-stage.sh <label> <model> <thinking|-> <role-csv> <prompt>
#
#   thinking   medium | high | low | - (empty or "-" means: use the session default)
#   role-csv   one or more role files, comma separated, appended in order
#
# Run with cwd = the worktree. It exists so the tmux command stays one line, and so the stream /
# answer / exit-code split lives in one place instead of being re-quoted at every call site:
#
#   stdout -> logs/<label>.answer.md   the final answer, clean, no ANSI
#   stderr -> logs/<label>.log         the live stream: text, thinking, tool calls, results
#   exit   -> state/<label>.exit       the only completion signal the loop trusts
#
# Extensions are disabled except the vendored stream-output one: no stage needs plannotator,
# context-mode, rtk, subagents or MCP, and loading them costs ~2s of startup and extra prompt
# weight on every stage.
#
# PL_STREAM controls the stream: "all" (default), "message,tools" (quieter), or "off".
# A heartbeat prints every 15s when the log stops growing, so a long silent provider call never
# looks like a hung pane.
set -uo pipefail

LABEL=${1:?usage: run-stage.sh <label> <model> <thinking|-> <role-csv> <prompt>}
MODEL=${2:?}
THINKING=${3:-}
ROLES=${4:?}
PROMPT=${5:?}

HERE=$(cd "$(dirname "$0")" && pwd)
EXT="$HERE/../extensions/stream-output.ts"
LOOP=.pi/pragmatic-loop-engineering
STREAM=${PL_STREAM:-all}
LOG="$LOOP/logs/$LABEL.log"
ANSWER="$LOOP/logs/$LABEL.answer.md"

mkdir -p "$LOOP/logs" "$LOOP/state" "$LOOP/state/sessions"
: > "$LOG"

if [ ! -f "$EXT" ]; then
  echo "run-stage: missing extension $EXT" >&2
  printf '1' > "$LOOP/state/$LABEL.exit"
  exit 1
fi

{
  printf '\033[1m== %s ==\033[0m\n' "$LABEL"
  printf '\033[90mmodel %s%s\033[0m\n\n' "$MODEL" "${THINKING:+ · thinking $THINKING}"
} >&2

args=(-p --no-extensions -e "$EXT" --model "$MODEL"
      --session-dir "$LOOP/state/sessions" --name "$LABEL")
[ -n "$THINKING" ] && [ "$THINKING" != "-" ] && args+=(--thinking "$THINKING")
[ "$STREAM" != "off" ] && args+=(--stream="$STREAM")

IFS=',' read -ra role_files <<< "$ROLES"
for r in "${role_files[@]}"; do
  [ -n "$r" ] && args+=(--append-system-prompt "$r")
done

# stderr is teed so the pane fills live *and* the log keeps a copy. Process substitution keeps
# stdout and stderr separate: the answer file stays clean while the stream stays visible.
pi "${args[@]}" "$PROMPT" > "$ANSWER" 2> >(tee "$LOG" >&2) &
PI_PID=$!

# Heartbeat: if the log has not grown in 15s, say so. Silence is indistinguishable from a hang
# otherwise, and a hung-looking pane is how you end up babysitting the loop.
(
  quiet=0
  last=-1
  while kill -0 "$PI_PID" 2>/dev/null; do
    sleep 5
    size=$(wc -c < "$LOG" 2>/dev/null || echo 0)
    if [ "$size" = "$last" ]; then
      quiet=$((quiet + 5))
      if [ "$quiet" -ge 15 ]; then
        printf '\033[90m· still working — no output for %ss\033[0m\n' "$quiet" >&2
        quiet=0
      fi
    else
      quiet=0
      last=$size
    fi
  done
) &
WD=$!

wait "$PI_PID"
rc=$?
kill "$WD" 2>/dev/null
wait "$WD" 2>/dev/null

# Let tee finish flushing before anything reads the log.
sleep 0.2

printf '%s' "$rc" > "$LOOP/state/$LABEL.exit"

if [ "$rc" -ne 0 ]; then
  printf '\033[31m== %s failed (exit %s) ==\033[0m\n' "$LABEL" "$rc" >&2
else
  printf '\033[32m== %s done ==\033[0m\n' "$LABEL" >&2
fi
exit "$rc"

#!/usr/bin/env bash
# The loop. Spec → implement → review ⇄ fix → evidence → sign-off.
#
# Runs on tmux, always. Every stage is its own `pi` process in its own tmux window, in one
# session, so you can watch it work, attach when something looks wrong, and read the transcript
# afterwards. There is no second runner: if tmux is missing this stops and says so.
#
#   loop.sh <slug> [options]
#
#   --repo <path>       repo to work in (default: cwd)
#   --max-rounds <n>    default 3, and 3 is the ceiling the skill is designed around
#   --resume            continue an existing run: skip the implementer, keep the commit
#   --dry-run           print the plan and the resolved models, change nothing
#   --keep-session      leave the tmux session running when the run ends (default: close it)
#
# Watching:
#   tmux attach -t pl-<slug>                            one window per stage
#   tmux list-windows -t pl-<slug>
#   tmux capture-pane -pt pl-<slug>:review-1 -S -200    dump a stage's output
#   scripts/status.sh <slug>                            one-screen summary
#
# Refuses to start unless all of these hold:
#   1. tmux is installed
#   2. a spec exists and was approved in Plannotator (spec.decision.json)
#   3. the evidence harness exists and is executable
#   4. the harness self-test went red (proof/harness.txt)
#   5. the base-commit proof exists and has no MISMATCH rows
#   6. implementerModel and reviewerModel are set and different
#
# Exit codes: 0 converged · 1 blocked/escalated · 2 bad preconditions · 3 max rounds reached
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)

REPO=$(pwd); SLUG=""; MAX=3; DRY=0; RESUME=0; KEEP_SESSION=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --max-rounds) MAX=$2; shift 2 ;;
    --resume) RESUME=1; shift ;;
    --dry-run) DRY=1; shift ;;
    --kill-session) KEEP_SESSION=0; shift ;;
    --keep-session) KEEP_SESSION=1; shift ;;
    --runner|--no-herdr|--keep-workspaces) echo "loop: the runner is tmux, always. See --help." >&2; exit 2 ;;
    -*) echo "unknown flag: $1" >&2; exit 2 ;;
    *) SLUG=$1; shift ;;
  esac
done

die() { echo "loop: $*" >&2; exit 2; }
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

[ -n "$SLUG" ] || die "usage: loop.sh <slug> [--repo PATH]"

# --- tmux, or nothing ------------------------------------------------------------------------
if ! command -v tmux >/dev/null 2>&1; then
  cat >&2 <<'EOF'
loop: tmux is not installed.

Every stage runs as a separate pi process in its own tmux window, so tmux is required. Install
it with your package manager:

    apt install tmux      /    brew install tmux      /    pacman -S tmux

Then run this again.
EOF
  exit 2
fi

SESSION="pl-$SLUG"

cd "$REPO" || die "no repo: $REPO"
git rev-parse --git-dir >/dev/null 2>&1 || die "not a git repo: $REPO"

LOOP=".pi/pragmatic-loop-engineering"
SPEC="$LOOP/specs/$SLUG.md"
STATE="$LOOP/state"; LOGS="$LOOP/logs"; FIND="$LOOP/findings"; SESSIONS="$STATE/sessions"
mkdir -p "$STATE" "$LOGS" "$FIND" "$LOOP/diff" "$SESSIONS"

[ "$MAX" -le 3 ] || die "max-rounds is capped at 3 — a fourth round means the deliverable was too big"
[ -f "$SPEC" ] || die "no spec: $SPEC"

if tmux has-session -t "$SESSION" 2>/dev/null; then
  die "tmux session $SESSION already exists — attach to it, or kill it: tmux kill-session -t $SESSION"
fi

# --- preconditions ---------------------------------------------------------------------------
dec="$LOOP/specs/$SLUG.decision.json"
[ -f "$dec" ] || die "spec not reviewed: run scripts/spec-review.sh $SPEC"
python3 - "$dec" <<'PY' || exit 2
import json, sys
d = json.load(open(sys.argv[1]))
ok = str(d.get("decision") or d.get("status") or "").lower() in {"approved", "approve", "accepted", "pass"}
if not ok:
    print(f"spec was not approved ({d.get('decision') or d.get('status')})", file=sys.stderr)
    sys.exit(1)
PY

"$HERE/spec-lint.sh" "$SLUG" >/dev/null 2>&1 \
  || die "the spec no longer passes spec-lint — run scripts/spec-lint.sh $SLUG and fix the gaps, then re-approve it"

[ -x "$LOOP/evidence/run.sh" ] || die "no executable evidence harness: $LOOP/evidence/run.sh"
[ -f "$LOOP/proof/harness.txt" ] || die "harness never proven red: run scripts/selftest-harness.sh"
grep -q '^exit:' "$LOOP/proof/harness.txt" && ! grep -q '^exit:    0' "$LOOP/proof/harness.txt" \
  || die "harness self-test does not record a red result — see $LOOP/proof/harness.txt"

[ -f "$LOOP/proof/base-proof.txt" ] || die "no base-commit proof: run scripts/base-proof.sh $SLUG at stage 1, before any implementation"
grep -q 'MISMATCH' "$LOOP/proof/base-proof.txt" \
  && die "base proof has MISMATCH rows — a 'new' row already passed before the work, so its evidence proves nothing: $LOOP/proof/base-proof.txt"

MODEL_A=$("$HERE/config.sh" get implementerModel 2>/dev/null) || die "implementerModel unset: scripts/config.sh set implementerModel <provider/model>"
MODEL_B=$("$HERE/config.sh" get reviewerModel 2>/dev/null)    || die "reviewerModel unset: scripts/config.sh set reviewerModel <provider/model>"
[ "$MODEL_A" != "$MODEL_B" ] || die "reviewer and implementer are the same model — the loop's only independent opinion is gone"

BASE=$(sed -n 's/^base_commit:[[:space:]]*//p' "$SPEC" | head -1 | tr -d ' `')
BRANCH="loop/$SLUG"

say "pragmatic-loop: $SLUG"
printf 'repo       %s\nspec       %s\nbase       %s\nbranch     %s\nsession    %s\nimplement  %s\nreview     %s\nrounds     max %d\n' \
  "$REPO" "$SPEC" "$BASE" "$BRANCH" "$SESSION" "$MODEL_A" "$MODEL_B" "$MAX"

if [ "$DRY" -eq 1 ]; then
  echo; echo "dry run — nothing changed."; exit 0
fi

# --- worktree --------------------------------------------------------------------------------
if [ "$RESUME" -eq 0 ]; then
  if git worktree list --porcelain | grep -q "branch refs/heads/$BRANCH$"; then
    die "a worktree for $BRANCH already exists — use --resume, or remove it first"
  fi
  WT="$REPO/.loop-worktrees/$SLUG"
  git worktree add -q -b "$BRANCH" "$WT" || die "could not create worktree $WT"
else
  WT=$(git worktree list --porcelain | awk -v b="branch refs/heads/$BRANCH" '$1=="worktree"{w=$2} $0==b{print w}' | head -1)
  [ -n "$WT" ] || die "no worktree on $BRANCH to resume — run without --resume"
  echo "resuming in $WT"
fi
echo "worktree   $WT"

[ -d "$WT" ] || die "worktree does not exist: $WT"
cd "$WT" || die "cannot enter worktree: $WT"
mkdir -p "$STATE" "$LOGS" "$FIND" "$LOOP/diff" "$SESSIONS"

# Stage-1 artifacts are written before the first commit, so a worktree cut from the base commit
# may not have them yet. Copy them in rather than requiring a commit that does not exist.
for d in specs evidence proof findings; do
  if [ -d "$REPO/.pi/pragmatic-loop-engineering/$d" ] && [ ! -e "$WT/.pi/pragmatic-loop-engineering/$d" ]; then
    mkdir -p "$WT/.pi/pragmatic-loop-engineering"
    cp -R "$REPO/.pi/pragmatic-loop-engineering/$d" "$WT/.pi/pragmatic-loop-engineering/$d"
  fi
done

# The reference point for diffs and for "exactly one commit" is where this worktree started, not
# the base_commit a human typed at stage 1. Those differ whenever the spec and harness were
# committed after the base was recorded — which is the normal case.
START=$(git rev-parse HEAD)
echo "$START" > "$STATE/start.sha"
echo "start      $START"
echo "$SESSION" > "$STATE/session.name"

# --- session ---------------------------------------------------------------------------------
# One tmux session per run, with a keeper window. Stage windows close when their command exits —
# no "Pane is dead" litter — and the keeper keeps the session alive between stages. The session
# is closed when the loop ends unless --keep-session was passed.
ensure_session() {
  if ! tmux has-session -t "$SESSION" 2>/dev/null; then
    tmux new-session -d -s "$SESSION" -n loop -c "$WT" 'exec sleep infinity' \
      || die "tmux new-session failed"
    tmux set-option -t "$SESSION" status-left "[#S] " >/dev/null 2>&1 || true
    echo "  watching: tmux attach -t $SESSION"
  fi
}

end_session() {
  local rc=$?
  if tmux has-session -t "$SESSION" 2>/dev/null; then
    if [ "$KEEP_SESSION" -eq 1 ]; then
      echo "tmux session $SESSION kept — tmux kill-session -t $SESSION when done"
    else
      tmux kill-session -t "$SESSION" 2>/dev/null && echo "tmux session $SESSION closed"
    fi
  fi
  return $rc
}
trap end_session EXIT

# --- launching -------------------------------------------------------------------------------
wait_exit() {   # $1 = label, $2 = timeout seconds
  local f="$STATE/$1.exit" waited=0
  while [ ! -f "$f" ]; do
    sleep 3; waited=$((waited + 3))
    if [ "$waited" -ge "$2" ]; then
      echo "timeout waiting for $1 after ${2}s. Look without attaching:" >&2
      echo "  tmux capture-pane -pt $SESSION:$1 -S -200" >&2
      echo "  tail -40 $LOGS/$1.log" >&2
      return 124
    fi
  done
  cat "$f"
}

run_agent() {   # $1 label, $2 model, $3 role file, $4 prompt, [$5 timeout]
  local label=$1 model=$2 role=$3 prompt=$4 tmo=${5:-3600}
  rm -f "$STATE/$label.exit"

  say "$label  ($model)"

  # The stage runs through run-stage.sh so the stream/answer/exit split is defined in one place:
  #   logs/<label>.log        live stream (text, tool calls) — what the pane shows
  #   logs/<label>.answer.md  the final answer, clean
  #   state/<label>.exit      the only completion signal the loop trusts
  # The agent's own pi session is kept too: pi --session-dir <state>/sessions -r
  local cmd
  cmd=$(printf 'bash %q %q %q %q %q' \
        "$HERE/run-stage.sh" "$label" "$model" "$ROOT/$role" "$prompt")

  ensure_session
  tmux new-window -t "$SESSION:" -n "$label" -c "$WT" "$cmd" >/dev/null \
    || die "tmux new-window failed for $label"
  # Focus the live stage, so attaching shows the thing that is actually running.
  tmux select-window -t "$SESSION:$label" >/dev/null 2>&1 || true

  wait_exit "$label" "$tmo"
}

# --- implement --------------------------------------------------------------------------------
if [ "$RESUME" -eq 0 ]; then
  run_agent implementer "$MODEL_A" roles/implementer.md \
    "Implement the deliverable in $SPEC.

Write the tests first, run each before the implementation exists, save its failing output to
$LOOP/proof/<row>.txt, then implement until green, then make one commit. Do not touch
$LOOP/evidence/. Do not touch the spec. Do not weaken a test." 3600
  rc=$?
  [ "$rc" -eq 0 ] || { echo "implementer failed (exit $rc) — tail of $LOGS/implementer.log:" >&2; tail -20 "$LOGS/implementer.log" >&2; exit 1; }
  n=$(git rev-list --count "$START"..HEAD)
  [ "$n" -eq 1 ] || die "expected exactly 1 commit since the worktree start, found $n"
fi

# --- review / fix rounds ----------------------------------------------------------------------
prev_sig=""
round=1
while [ "$round" -le "$MAX" ]; do
  say "round $round"
  changed=$(git diff --name-only "$START")
  tests=$(printf '%s\n' "$changed" | grep -E '(^|/)(test|tests|spec|__tests__)/|\.(test|spec)\.' || true)
  if [ -n "$tests" ]; then
    git diff "$START" -- $tests > "$LOOP/diff/tests.diff"
  else
    : > "$LOOP/diff/tests.diff"
  fi
  git diff "$START" -- . ":(exclude)$LOOP" > "$LOOP/diff/impl.diff"

  "$HERE/taint.sh" snapshot >/dev/null
  run_agent "review-$round" "$MODEL_B" roles/reviewer.md \
    "Review round $round for this repo.

Spec: $SPEC
Test changes: $LOOP/diff/tests.diff
Implementation changes: $LOOP/diff/impl.diff
Failing-first proofs: $LOOP/proof/
Base commit: $START

Write your findings JSON to $FIND/$round.json" 3600
  rrc=$?

  if ! "$HERE/taint.sh" check >/dev/null 2>&1; then
    touches=$(( $(cat "$STATE/taint-count" 2>/dev/null || echo 0) + 1 ))
    echo "$touches" > "$STATE/taint-count"
    echo "round $round discarded: the reviewer modified the worktree" >&2
    if [ "$touches" -ge 2 ]; then
      echo "two tainted rounds in a row — stopping and alerting. This is a misconfigured run, not a bad model." >&2
      exit 1
    fi
    continue
  fi
  echo 0 > "$STATE/taint-count"

  [ "$rrc" -eq 0 ] || { echo "reviewer exited $rrc — see $LOGS/review-$round.log" >&2; tail -15 "$LOGS/review-$round.log" >&2; exit 1; }
  [ -f "$FIND/$round.json" ] || die "reviewer wrote no findings to $FIND/$round.json"

  read -r b ma ni < <("$HERE/nitpicks.sh" --count "$FIND/$round.json")
  printf 'verdict    %s blocker, %s major, %s nit\n' "$b" "$ma" "$ni"

  sig=$(python3 - "$FIND/$round.json" <<'PY'
import json, sys, re
d = json.load(open(sys.argv[1]))
for f in sorted(d.get("findings", []), key=lambda f: (f.get("location") or "", f.get("id") or "")):
    if f.get("severity") in ("blocker", "major"):
        print(re.sub(r"\W+", "-", (f.get("location") or "") + "-" + (f.get("claim") or "")[:40]).lower())
PY
)
  if [ -n "$prev_sig" ] && [ -n "$sig" ]; then
    dup=$(comm -12 <(printf '%s\n' "$prev_sig" | sort) <(printf '%s\n' "$sig" | sort) | head -3)
    if [ -n "$dup" ]; then
      echo "the same finding survived two attempts — escalating instead of retrying:" >&2
      printf '  %s\n' "$dup" >&2
      exit 1
    fi
  fi
  prev_sig=$sig

  if [ "$b" -eq 0 ] && [ "$ma" -eq 0 ]; then
    say "converged after $round round(s)"
    break
  fi

  if [ "$round" -ge "$MAX" ]; then
    say "max rounds reached with $b blocker(s) and $ma major(s) still open"
    echo "escalating — this is the loop telling you the deliverable was too big:" >&2
    python3 - "$FIND/$round.json" <<'PY' >&2
import json, sys
for f in json.load(open(sys.argv[1])).get("findings", []):
    if f.get("severity") in ("blocker", "major"):
        print(f"  {f['severity']} {f.get('location')} — {f.get('claim')}")
PY
    exit 3
  fi

  "$HERE/nitpicks.sh" --filter "$FIND/$round.json" "$FIND/$round.fix.json"
  run_agent "fix-$round" "$MODEL_A" roles/fixer.md \
    "Fix round $round.

Spec: $SPEC
Findings to address: $FIND/$round.fix.json

Address every blocker and major in that file, then amend the existing commit. Do not touch the
spec or $LOOP/evidence/." 3600
  frc=$?
  [ "$frc" -eq 0 ] || { echo "fixer exited $frc — see $LOGS/fix-$round.log" >&2; tail -15 "$LOGS/fix-$round.log" >&2; exit 1; }

  n=$(git rev-list --count "$START"..HEAD)
  [ "$n" -eq 1 ] || die "commit pile detected: $n commits since the worktree start — the fixer must amend, not add"
  round=$((round + 1))
done

# --- evidence + sign-off ----------------------------------------------------------------------
say "capturing evidence"
"$HERE/capture-evidence.sh" "$SLUG" --repo "$WT" || { echo "evidence capture failed — fix before sign-off" >&2; exit 1; }

say "rendering sign-off"
"$HERE/signoff.sh" "$SLUG" --repo "$WT" || exit 1

SHA=$(git rev-parse HEAD)
cat <<EOF

The loop is done. Nothing has been pushed.
  commit    $SHA
  evidence  $LOOP/runs/$SHA/
  signoff   $LOOP/signoff.md

Read it, decide the nitpicks, then sign off:
  scripts/spec-review.sh $LOOP/signoff.md --title "sign-off: $SLUG"

Watch or re-read the run:
  tmux attach -t $SESSION                      # one window per stage
  tmux list-windows -t $SESSION
  tmux capture-pane -pt $SESSION:review-1 -S -200
  pi --session-dir "$SESSIONS" -r              # reopen any agent's own session
  scripts/status.sh $SLUG
EOF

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
#   --max-rounds <n>    how many FIX rounds to allow: review, then n × (fix, re-review).
#                       Default 1, or `maxRounds` from the config — so the default run is one
#                       review, at most one fix, one re-review.
#                       The human is asked for this at the start of every run — see SKILL.md
#                       stage 0. Anything above 3 usually means the deliverable is too big.
#   --no-signoff        render the sign-off page but do not open Plannotator for it
#   --resume            continue an existing run: skip the implementer, keep the commit
#   --dry-run           print the plan and the resolved models, change nothing
#   --keep-session      leave the tmux session running when the run ends (default: close it)
#
# Each round is two gates:
#
#   1. preflight — tests + evidence, run by a script. Red here means there is nothing to judge,
#      so the round goes straight to the fixer and no review is spent on it.
#   2. review — two reviewers in parallel (defects, test integrity), merged into one verdict.
#
# Watching:
#   tmux attach -t pl-<slug>                            one window per stage
#   scripts/status.sh <slug>                            one-screen summary
#   tail -f .pi/pragmatic-loop-engineering/logs/<label>.log
#
# Refuses to start unless all of these hold:
#   1. tmux is installed
#   2. the spec passes spec-lint and was approved in Plannotator (spec.decision.json)
#   3. the evidence harness exists and is executable
#   4. the harness self-test went red (proof/harness.txt)
#   5. the base-commit proof exists and has no MISMATCH rows
#   6. implementerModel and reviewerModel are set and different
#
# Exit codes: 0 converged · 1 blocked/escalated · 2 bad preconditions · 3 max rounds reached
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)

REPO=$(pwd); SLUG=""; MAX=""; DRY=0; RESUME=0; KEEP_SESSION=0; SIGNOFF_UI=1
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --max-rounds) MAX=$2; shift 2 ;;
    --resume) RESUME=1; shift ;;
    --dry-run) DRY=1; shift ;;
    --keep-session) KEEP_SESSION=1; shift ;;
    --kill-session) KEEP_SESSION=0; shift ;;
    --no-signoff) SIGNOFF_UI=0; shift ;;
    --runner|--no-herdr|--keep-workspaces) echo "loop: the runner is tmux, always. See --help." >&2; exit 2 ;;
    -*) echo "unknown flag: $1" >&2; exit 2 ;;
    *) SLUG=$1; shift ;;
  esac
done

die() { echo "loop: $*" >&2; exit 2; }
say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

[ -n "$SLUG" ] || die "usage: loop.sh <slug> [--repo PATH]"

# Per-stage thinking. The reviewer is the slow one and the one whose quality matters most on the
# first round; `high` is deliberate, `max` was measurably not worth the wall time.
THINK_IMPL=medium
THINK_REVIEW=high
THINK_FIX=medium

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

# Default 1: a second round is a decision the human makes, not something the loop assumes.
[ -n "$MAX" ] || MAX=$("$HERE/config.sh" get maxRounds 2>/dev/null || echo 1)
case "$MAX" in ''|*[!0-9]*) die "--max-rounds must be a positive integer, got '$MAX'" ;; esac
[ "$MAX" -ge 0 ] || die "--max-rounds must be 0 or more"
[ "$MAX" -le 3 ] || echo "note: $MAX fix rounds requested. Above 3 usually means the deliverable should be split." >&2
# A "fix round" is a fix plus the re-review that checks it, so a budget of n allows n+1 reviews.
# Budget 0 is legal and means a single review with no repair loop.
ROUNDS=$((MAX + 1))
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
printf 'repo       %s\nspec       %s\nbase       %s\nbranch     %s\nsession    %s\nimplement  %s (%s)\nreview     %s (%s) ×2 parallel\nfix        %s (%s)\nrounds     up to %d fix round(s) = %d review round(s)\n' \
  "$REPO" "$SPEC" "$BASE" "$BRANCH" "$SESSION" "$MODEL_A" "$THINK_IMPL" "$MODEL_B" "$THINK_REVIEW" "$MODEL_A" "$THINK_FIX" "$MAX" "$ROUNDS"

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
  if [ -d "$REPO/$LOOP/$d" ] && [ ! -e "$WT/$LOOP/$d" ]; then
    mkdir -p "$WT/$LOOP"
    cp -R "$REPO/$LOOP/$d" "$WT/$LOOP/$d"
  fi
done

# The reference point for diffs and for "exactly one commit" is where this worktree started, not
# the base_commit a human typed at stage 1. Those differ whenever the spec and harness were
# committed after the base was recorded — which is the normal case.
START=$(git rev-parse HEAD)
echo "$START" > "$STATE/start.sha"
echo "$SESSION" > "$STATE/session.name"
echo "start      $START"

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

launch_agent() {  # $1 label, $2 model, $3 thinking, $4 roles (csv), $5 prompt
  local label=$1 model=$2 thinking=$3 roles=$4 prompt=$5
  rm -f "$STATE/$label.exit"
  ensure_session
  local cmd
  cmd=$(printf 'bash %q %q %q %q %q %q' \
        "$HERE/run-stage.sh" "$label" "$model" "$thinking" "$roles" "$prompt")
  tmux new-window -t "$SESSION:" -n "$label" -c "$WT" -e "PL_STREAM=${PL_STREAM:-all}" "$cmd" >/dev/null \
    || die "tmux new-window failed for $label"
  tmux select-window -t "$SESSION:$label" >/dev/null 2>&1 || true
}

run_agent() {     # launch + wait, for the sequential stages
  launch_agent "$1" "$2" "$3" "$4" "$5"
  say "$1  ($2)"
  wait_exit "$1" "${6:-3600}"
}

# --- implement --------------------------------------------------------------------------------
if [ "$RESUME" -eq 0 ]; then
  run_agent implementer "$MODEL_A" "$THINK_IMPL" "$ROOT/roles/implementer.md" \
    "Implement the deliverable in $SPEC.

Write the tests first, run each before the implementation exists, save its failing output to
$LOOP/proof/<row>.txt, then implement until green, then make one commit. Do not touch
$LOOP/evidence/. Do not touch the spec. Do not weaken a test." 3600
  rc=$?
  [ "$rc" -eq 0 ] || { echo "implementer failed (exit $rc) — tail of $LOGS/implementer.log:" >&2; tail -20 "$LOGS/implementer.log" >&2; exit 1; }
  n=$(git rev-list --count "$START"..HEAD)
  [ "$n" -eq 1 ] || die "expected exactly 1 commit since the worktree start, found $n"
fi

# --- rounds -----------------------------------------------------------------------------------
prev_sig=""
round=1
while [ "$round" -le "$ROUNDS" ]; do
  say "round $round"

  # 1. mechanical gate. Red here means there is nothing to review yet.
  if "$HERE/preflight.sh" "$SLUG" --round "$round" > "$STATE/preflight-$round.out" 2>&1; then
    echo "preflight   pass"
  else
    prc=$?
    if [ "$prc" -eq 2 ]; then
      tail -5 "$STATE/preflight-$round.out" >&2
      die "preflight could not run — see $STATE/preflight-$round.out"
    fi
    echo "preflight   fail — no review spent, straight to the fixer"
    sed -n 's/^preflight.*· //p' "$STATE/preflight-$round.out" | tail -3
  fi

  # 2. review, only if the mechanical gate passed
  if [ -f "$FIND/$round.json" ] && grep -q '"source": "preflight"' "$FIND/$round.json" 2>/dev/null; then
    echo "review      skipped (preflight findings)"
  else
    changed=$(git diff --name-only "$START")
    tests=$(printf '%s\n' "$changed" | grep -E '(^|/)(test|tests|spec|__tests__)/|\.(test|spec)\.' || true)
    if [ -n "$tests" ]; then
      git diff "$START" -- $tests > "$LOOP/diff/tests.diff"
    else
      : > "$LOOP/diff/tests.diff"
    fi
    git diff "$START" -- . ":(exclude)$LOOP" > "$LOOP/diff/impl.diff"

    "$HERE/taint.sh" snapshot >/dev/null

    common="Review round $round for this repo.

Spec: $SPEC
Test changes: $LOOP/diff/tests.diff
Implementation changes: $LOOP/diff/impl.diff
Failing-first proofs: $LOOP/proof/
Base commit: $START

The other review pass is running in parallel. Stay in your pass."

    launch_agent "review-defect" "$MODEL_B" "$THINK_REVIEW" \
      "$ROOT/roles/reviewer.md,$ROOT/roles/reviewer-defect.md" \
      "$common

Write your findings JSON to $FIND/$round.defect.json"
    launch_agent "review-tests" "$MODEL_B" "$THINK_REVIEW" \
      "$ROOT/roles/reviewer.md,$ROOT/roles/reviewer-test-integrity.md" \
      "$common

Write your findings JSON to $FIND/$round.test-integrity.json"

    rd=$(wait_exit "review-defect" 3600); rt=$(wait_exit "review-tests" 3600)
    [ "$rd" -eq 0 ] || { echo "defect reviewer exited $rd — $LOGS/review-defect.log" >&2; tail -12 "$LOGS/review-defect.log" >&2; exit 1; }
    [ "$rt" -eq 0 ] || { echo "test-integrity reviewer exited $rt — $LOGS/review-tests.log" >&2; tail -12 "$LOGS/review-tests.log" >&2; exit 1; }

    if ! "$HERE/taint.sh" check >/dev/null 2>&1; then
      touches=$(( $(cat "$STATE/taint-count" 2>/dev/null || echo 0) + 1 ))
      echo "$touches" > "$STATE/taint-count"
      echo "round $round discarded: a reviewer modified the worktree" >&2
      if [ "$touches" -ge 2 ]; then
        echo "two tainted rounds in a row — stopping and alerting. This is a misconfigured run, not a bad model." >&2
        exit 1
      fi
      round=$((round + 1))
      continue
    fi
    echo 0 > "$STATE/taint-count"

    "$HERE/merge-findings.sh" "$FIND/$round.json" \
      "$FIND/$round.defect.json" "$FIND/$round.test-integrity.json" || exit 1
  fi

  read -r b ma ni < <("$HERE/nitpicks.sh" --count "$FIND/$round.json")
  printf 'verdict     %s blocker, %s major, %s nit\n' "$b" "$ma" "$ni"
  # Findings are instructions to a fixer: a hedged claim is one it cannot follow. Warn only —
  # the round's verdict must not change because of a word.
  words=$("$HERE/prose-lint.sh" --claims --warn "$FIND/$round.json" 2>/dev/null | tail -1)
  case "$words" in *"0 worth fixing"*|"") ;; *) printf 'wording     %s\n' "$words" ;; esac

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

  if [ "$round" -ge "$ROUNDS" ]; then
    say "round budget spent ($MAX fix round(s), $round review(s)) with $b blocker(s) and $ma major(s) still open"
    echo "escalating — either the deliverable was too big or the round budget was too small:" >&2
    python3 - "$FIND/$round.json" <<'PY' >&2
import json, sys
for f in json.load(open(sys.argv[1])).get("findings", []):
    if f.get("severity") in ("blocker", "major"):
        print(f"  {f['severity']} {f.get('location')} — {f.get('claim')}")
PY
    exit 3
  fi

  "$HERE/nitpicks.sh" --filter "$FIND/$round.json" "$FIND/$round.fix.json"
  run_agent "fix-$round" "$MODEL_A" "$THINK_FIX" "$ROOT/roles/fixer.md" \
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

# The sign-off is a Plannotator review, not a chat message. This blocks until the human decides.
if [ "$SIGNOFF_UI" -eq 1 ]; then
  say "waiting for sign-off in Plannotator"
  "$HERE/spec-review.sh" "$LOOP/signoff.md" --no-lint --title "sign-off: $SLUG" || {
    echo "sign-off refused or not completed — the run stays open; annotate, fix, resume" >&2
    exit 1
  }
else
  echo "sign-off page rendered; --no-signoff so Plannotator was not opened"
fi

SHA=$(git rev-parse HEAD)
cat <<EOF

The loop is done. Nothing has been pushed.
  commit    $SHA
  evidence  $(cd "$WT" && pwd -P)/$LOOP/runs/$SHA/
  signoff   $(cd "$WT" && pwd -P)/$LOOP/signoff.md
EOF

if [ "$SIGNOFF_UI" -eq 1 ]; then
  echo "  decision  $LOOP/signoff.decision.json   (signed off in Plannotator)"
else
  cat <<EOF

Sign off in Plannotator — that is the merge decision, not a review of this text:
  scripts/signoff.sh $SLUG --repo "$WT" --present

Every artifact on the page is an absolute file:// link, so the evidence is one click away.
EOF
fi

cat <<EOF

Re-read the run:
  tmux attach -t $SESSION                      # only if you passed --keep-session
  pi --session-dir "$WT/$SESSIONS" -r          # reopen any agent's own session
  scripts/status.sh $SLUG --repo "$WT"
EOF

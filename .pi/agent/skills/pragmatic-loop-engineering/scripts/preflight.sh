#!/usr/bin/env bash
# The cheap gate that runs before any model review.
#
#   preflight.sh <slug> --round N [--repo <path>]
#
# Two mechanical questions, both answered by a script rather than by a reviewer:
#
#   1. does the test suite pass?
#   2. does the evidence harness report every DoD row as PASS?
#
# If either fails there is nothing for a reviewer to judge yet, so the round goes straight to the
# fixer. That is where most of the speed comes from: a review is spent on judgement, not on
# discovering that `npm test` is red.
#
# On failure it writes findings/<round>.json in the normal schema, so the rest of the loop does
# not need to know the difference between a preflight failure and a reviewed one.
#
# Exit 0 = both pass. Exit 1 = wrote findings, hand them to the fixer. Exit 2 = cannot run.
set -uo pipefail

SLUG=${1:?usage: preflight.sh <slug> --round N [--repo PATH]}
shift || true
ROUND=""
REPO=$(pwd)
while [ $# -gt 0 ]; do
  case "$1" in
    --round) ROUND=$2; shift 2 ;;
    --repo) REPO=$2; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done
[ -n "$ROUND" ] || { echo "preflight: --round is required" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
cd "$REPO" || exit 2
LOOP=.pi/pragmatic-loop-engineering
[ -d "$LOOP" ] || { echo "preflight: no $LOOP — run init.sh first" >&2; exit 2; }
mkdir -p "$LOOP/findings" "$LOOP/state"

FINDINGS="$LOOP/findings/$ROUND.json"
TESTS_LOG="$LOOP/state/preflight-$ROUND.tests.log"

# --- 1. tests --------------------------------------------------------------------------------
TEST_CMD=$("$HERE/discover-tests.sh" --json 2>/dev/null \
  | python3 -c 'import json,sys;print(json.load(sys.stdin).get("test") or "")' 2>/dev/null)
[ -n "$TEST_CMD" ] || { echo "preflight: no test command found — run discover-tests.sh" >&2; exit 2; }

echo "preflight $ROUND · tests: $TEST_CMD"
set +e
( eval "$TEST_CMD" ) > "$TESTS_LOG" 2>&1
TEST_RC=$?
set -e
echo "preflight $ROUND · tests exit $TEST_RC"

# --- 2. evidence -----------------------------------------------------------------------------
EV_LOG="$LOOP/state/preflight-$ROUND.evidence.log"
echo "preflight $ROUND · evidence capture"
set +e
"$HERE/capture-evidence.sh" "$SLUG" --repo "$REPO" --preflight > "$EV_LOG" 2>&1
EV_RC=$?
set -e
echo "preflight $ROUND · evidence exit $EV_RC"

if [ "$TEST_RC" -eq 0 ] && [ "$EV_RC" -eq 0 ]; then
  rm -f "$FINDINGS"
  echo "preflight $ROUND · pass"
  exit 0
fi

# --- 3. turn the failures into findings ------------------------------------------------------
python3 - "$LOOP" "$ROUND" "$FINDINGS" "$TESTS_LOG" "$TEST_RC" "$EV_LOG" "$EV_RC" <<'PY'
import json, os, re, sys

loop, rnd, out, tests_log, test_rc, ev_log, ev_rc = sys.argv[1:8]
findings = []

def first_failure(path, pattern):
    try:
        for i, line in enumerate(open(path, errors="replace"), 1):
            if re.search(pattern, line, re.I):
                return i, line.strip()[:160]
    except OSError:
        pass
    return 1, ""

if int(test_rc) != 0:
    line_no, text = first_failure(tests_log, r"fail|error|not ok|✖|AssertionError")
    findings.append({
        "id": "F1",
        "kind": "dod-gap",
        "severity": "blocker",
        "location": f"{tests_log}:{max(line_no, 1)}",
        "claim": f"the test suite fails: {text or 'see log'}",
        "evidence": f"`{tests_log}` exit {test_rc}",
        "fix": "make the suite pass — the round is not reviewable while it is red",
    })

# Evidence rows that are not PASS.
if int(ev_rc) != 0:
    run_dir = None
    try:
        for line in open(ev_log, errors="replace"):
            m = re.search(r"capturing into (\S+)", line)
            if m:
                run_dir = m.group(1)
    except OSError:
        pass
    status = os.path.join(run_dir, "status.tsv") if run_dir else ""
    rows = []
    if status and os.path.exists(status):
        for i, line in enumerate(open(status), 1):
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2 and parts[1] != "PASS":
                rows.append((i, parts[0], parts[1], parts[2] if len(parts) > 2 else ""))
    if not rows:
        findings.append({
            "id": f"F{len(findings) + 1}",
            "kind": "evidence-gap",
            "severity": "blocker",
            "location": f"{ev_log}:1",
            "claim": "the evidence harness did not produce a clean status.tsv",
            "evidence": f"`{ev_log}` exit {ev_rc}",
            "fix": "make evidence/run.sh report every DoD row as PASS",
        })
    for line_no, rid, verdict, detail in rows:
        findings.append({
            "id": f"F{len(findings) + 1}",
            "kind": "dod-gap",
            "severity": "blocker",
            "dod": rid,
            "location": f"{status}:{line_no}",
            "claim": f"evidence row {rid} is {verdict}{(': ' + detail) if detail else ''}",
            "evidence": f"`{run_dir}`",
            "fix": "make the DoD row true, then re-run the harness",
        })

counts = {s: sum(f["severity"] == s for f in findings) for s in ("blocker", "major", "nit")}
json.dump({
    "source": "preflight",
    "round": int(rnd),
    "verdict": "block" if counts["blocker"] or counts["major"] else "pass",
    "counts": counts,
    "dod": [],
    "findings": findings,
}, open(out, "w"), indent=2)
open(out, "a").write("\n")
print(f"preflight {rnd} · wrote {len(findings)} blocker(s) → {out}")
PY

echo "preflight $ROUND · fail — handing $FINDINGS to the fixer"
exit 1

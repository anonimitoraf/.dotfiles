#!/usr/bin/env bash
# Scaffold .pi/pragmatic-loop-engineering/ in a repo.
#
#   init.sh [--repo <path>] [--force]
#
# Creates the uniform directory, copies the evidence harness templates, and appends the ignore
# rules. Idempotent: an existing harness is never overwritten without --force, because a later
# run must reuse it rather than start a second one.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
REPO=$(pwd); FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --force) FORCE=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

cd "$REPO" || exit 2
LOOP=.pi/pragmatic-loop-engineering

mkdir -p "$LOOP"/{specs,evidence,runs,proof,findings,diff,logs,state}

if [ -x "$LOOP/evidence/run.sh" ] && [ "$FORCE" -eq 0 ]; then
  echo "evidence harness already exists — reuse and extend it:"
  echo "  $LOOP/evidence/run.sh"
else
  cp "$ROOT/templates/evidence/run.sh" "$LOOP/evidence/run.sh"
  chmod +x "$LOOP/evidence/run.sh"
  echo "created $LOOP/evidence/run.sh (adapt it, then write one capture per DoD row)"
fi

for t in example.spec.ts example.api.sh example.sql.sh; do
  [ -e "$LOOP/evidence/$t" ] || cp "$ROOT/templates/evidence/$t" "$LOOP/evidence/$t"
done
[ -e "$LOOP/evidence/README.md" ] || cp "$ROOT/templates/evidence/README.md" "$LOOP/evidence/README.md"
chmod +x "$LOOP/evidence/"*.sh 2>/dev/null

GITIGNORE="$REPO/.gitignore"
touch "$GITIGNORE"
for line in "$LOOP/runs/" "$LOOP/logs/" "$LOOP/state/" "$LOOP/diff/"; do
  grep -qxF "$line" "$GITIGNORE" || printf '%s\n' "$line" >> "$GITIGNORE"
done

if [ ! -e "$LOOP/specs/example.md" ] && ! ls "$LOOP/specs/"*.md >/dev/null 2>&1; then
  cp "$ROOT/templates/spec.md" "$LOOP/specs/example.md"
  echo "created $LOOP/specs/example.md (copy it to <slug>.md and fill it in)"
fi

echo
echo "next:"
echo "  1. $LOOP/specs/<slug>.md — DoD rows, evidence plan, severity"
echo "  2. $LOOP/evidence/run.sh — one capture per DoD row"
echo "  3. $HERE/discover-tests.sh"
echo "  4. $HERE/selftest-harness.sh"
echo "  5. $HERE/spec-review.sh $LOOP/specs/<slug>.md"
echo "  6. $HERE/loop.sh <slug>"

#!/usr/bin/env bash
# Taint check: did the reviewer modify the worktree it is supposed to judge?
#
#   taint.sh snapshot [--repo <path>]    record the current state
#   taint.sh check    [--repo <path>]    compare; exit 1 if anything moved
#   taint.sh run -- <command...>         snapshot, run, check
#
# The reviewer gets every tool, including edit/write and bash. That is a deliberate policy, and
# it is only safe because a round that changes the tree is discarded. A reviewer that tweaks a
# file and then approves is worse than no review at all.
#
# Fingerprint = HEAD + the exact working-tree status + a hash of the full diff, so a modified
# file, a new file, or a new commit all count as movement.
#
# It cannot catch a change that is reverted before the check. If that ever matters, hand the
# reviewer a copy of the worktree instead: full tools, zero reach.
set -uo pipefail

REPO=$(pwd)
MODE=${1:-}
shift || true
CMD=()

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --) shift; CMD=("$@"); break ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

STATE="$REPO/.pi/pragmatic-loop-engineering/state"
MARK="$STATE/taint.fingerprint"

# .pi/pragmatic-loop-engineering/ is the loop's own bookkeeping — the reviewer is *supposed* to write findings
# there. Only the code under review counts as the thing that must not move.
EXCLUDES=(':(exclude).pi/pragmatic-loop-engineering')

fingerprint() {
  git -C "$REPO" rev-parse HEAD 2>/dev/null
  git -C "$REPO" status --porcelain --untracked-files=normal -- . "${EXCLUDES[@]}" 2>/dev/null | sort
  git -C "$REPO" diff HEAD -- . "${EXCLUDES[@]}" 2>/dev/null | sha256sum | cut -d' ' -f1
}

case "$MODE" in
  snapshot)
    mkdir -p "$STATE"
    fingerprint > "$MARK"
    echo "fingerprint recorded ($(wc -l < "$MARK") lines)"
    ;;
  check)
    [ -f "$MARK" ] || { echo "no snapshot — run: taint.sh snapshot" >&2; exit 2; }
    if diff -q "$MARK" <(fingerprint) >/dev/null 2>&1; then
      echo "clean: the tree did not change"
      exit 0
    fi
    echo "TAINTED: the tree changed during the round" >&2
    diff "$MARK" <(fingerprint) | sed 's/^/  /' >&2 || true
    exit 1
    ;;
  run)
    [ ${#CMD[@]} -gt 0 ] || { echo "usage: taint.sh run -- <command...>" >&2; exit 2; }
    "${BASH_SOURCE[0]}" snapshot --repo "$REPO" >/dev/null
    set +e
    "${CMD[@]}"
    rc=$?
    set -e
    if ! "${BASH_SOURCE[0]}" check --repo "$REPO"; then
      exit 1
    fi
    exit $rc
    ;;
  *)
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac

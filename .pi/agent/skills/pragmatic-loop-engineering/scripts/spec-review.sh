#!/usr/bin/env bash
# Stage 1 (and stage 10): present a document in Plannotator and block until a decision.
#
#   spec-review.sh <file.md> [--present <proposal.md>] [--title "..."] [--no-lint] [--force]
#
#   --present   lint <file.md> but put <proposal.md> in front of the human, and record the
#               decision next to <file.md>. Stage 1 uses this: the spec is the machine-readable
#               truth, the proposal is the readable form of it (scripts/proposal.sh).
#   --no-lint   the document is not a spec (the sign-off page, for instance)
#
# Exit 0  approved
# Exit 1  refused / not approved, or the request was rejected (see the message)
# Exit 2  usage or startup error, including "no reviewer" config problems
#
# Writes the decision JSON to <file>.decision.json next to the document, so the approval is
# recorded rather than implied. Annotations are echoed to stderr for the agent to act on.
#
# Why this exists: the spec gate is a review, not a chat message. The human annotates, the agent
# revises, finally the human approves. Approval is an artifact, not a vibe.
set -uo pipefail

FILE=${1:-}
[ -n "$FILE" ] || { echo "usage: spec-review.sh <file.md> [--title TEXT] [--force]" >&2; exit 2; }
[ -f "$FILE" ] || { echo "no such file: $FILE" >&2; exit 2; }
shift || true

TITLE=""
FORCE=0
NOLINT=0
PRESENT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --title) TITLE=${2:-}; shift 2 ;;
    --present) PRESENT=${2:-}; shift 2 ;;
    --no-lint) NOLINT=1; shift ;;
    --force) FORCE=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

[ -n "$PRESENT" ] || PRESENT=$FILE
[ -f "$PRESENT" ] || { echo "no such file: $PRESENT" >&2; exit 2; }

# Stage 1 is not finished until the spec is lint-clean. Presenting a spec with an unresolved open
# question wastes the human's review and buys you three rounds of arguing about intent later.
HERE=$(cd "$(dirname "$0")" && pwd)
if [ "$FORCE" -eq 0 ] && [ "$NOLINT" -eq 0 ] && [ -x "$HERE/spec-lint.sh" ]; then
  if ! "$HERE/spec-lint.sh" "$FILE"; then
    echo >&2
    echo "refusing to present: fix the gaps above, or pass --force if you know better." >&2
    exit 2
  fi
  echo >&2
fi

command -v plannotator >/dev/null 2>&1 || { echo "plannotator not on PATH" >&2; exit 2; }

# spec.md -> spec.decision.json
case "$FILE" in
  *.md) RESULT="${FILE%.md}.decision.json" ;;
  *)    RESULT="$FILE.decision.json" ;;
esac

args=(annotate "$PRESENT" --gate --json --require-approval --result-file "$RESULT")
[ -n "$TITLE" ] && args+=(--title "$TITLE")

# The UI needs a hostname the session answers on. Remote/tailnet use requires
# PLANNOTATOR_ALLOWED_HOSTS (set globally) plus a tailscale serve mapping.
if [ -n "${PLANNOTATOR_ALLOWED_HOSTS:-}" ] && command -v tailscale >/dev/null 2>&1; then
  echo "note: tailnet access expects:  tailscale serve --bg --https=${PLANNOTATOR_PORT:-36687} http://127.0.0.1:${PLANNOTATOR_PORT:-36687}" >&2
fi

plannotator "${args[@]}"
rc=$?

if [ -f "$RESULT" ]; then
  echo "--- decision recorded: $RESULT ---" >&2
  python3 - "$RESULT" <<'PY' >&2 2>/dev/null || cat "$RESULT" >&2
import json, sys
d = json.load(open(sys.argv[1]))
print("decision:", d.get("decision") or d.get("status") or "?")
for a in d.get("annotations") or []:
    loc = a.get("line") or a.get("section") or a.get("file") or "?"
    kind = a.get("kind") or a.get("type") or "note"
    print(f"  [{kind}] {loc}: {a.get('text') or a.get('comment') or ''}".rstrip())
for c in d.get("comments") or []:
    print("  comment:", c)
PY
fi

case $rc in
  0) echo "approved: $PRESENT" >&2; [ "$PRESENT" != "$FILE" ] && echo "  (decision recorded for the spec: $FILE)" >&2; exit 0 ;;
  1) echo "not approved: $PRESENT (revise, then run this again)" >&2; exit 1 ;;
  *) echo "review failed to run (rc=$rc): $PRESENT" >&2; exit 2 ;;
esac

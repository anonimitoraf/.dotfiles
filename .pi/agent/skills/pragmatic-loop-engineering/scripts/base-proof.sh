#!/usr/bin/env bash
# Stage 1 proof: does this evidence harness actually discriminate?
#
#   base-proof.sh <slug> [--repo <path>] [--force]
#
# Runs the capture at the base commit, before any implementation exists, and compares each row's
# result against the `kind` declared in the spec:
#
#   kind = new    must be FAIL here. If it passes at base, it proves nothing about the work.
#   kind = guard  must be PASS here. If it fails at base, it was already broken.
#
# This is the same trick as a failing-first test, aimed at the evidence. It also tells you on
# day one whether the artifacts are deterministic: two runs that disagree are not evidence.
#
# Writes .pi/pragmatic-loop-engineering/proof/base-proof.txt. Exit 1 on any mismatch.
set -uo pipefail

SLUG=""
REPO=$(pwd)
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --force) FORCE=1; shift ;;
    -*) echo "unknown flag: $1" >&2; exit 2 ;;
    *) SLUG=$1; shift ;;
  esac
done

HERE=$(cd "$(dirname "$0")" && pwd)
LOOP="$REPO/.pi/pragmatic-loop-engineering"
SPEC="$LOOP/specs/$SLUG.md"
[ -f "$SPEC" ] || { echo "no spec: $SPEC" >&2; exit 2; }

BASE=$(sed -n 's/^base_commit:[[:space:]]*//p' "$SPEC" | head -1 | tr -d ' `')
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)

if [ -z "$BASE" ]; then
  echo "spec has no base_commit: line — record it at stage 1" >&2
  exit 2
fi

if [ "$HEAD_SHA" != "$BASE" ] && [ "$FORCE" -eq 0 ]; then
  cat >&2 <<EOF
refusing to compute the base proof: HEAD has moved.

  base_commit: $BASE
  HEAD:        $HEAD_SHA

The base proof only means something before the implementation lands. Run it at stage 1, or
pass --force if you know the working tree is still base-equivalent.
EOF
  exit 1
fi

echo "capturing at base $BASE"
"$HERE/capture-evidence.sh" "$SLUG" --repo "$REPO" --base || true

OUT="$LOOP/runs/base-$(git -C "$REPO" rev-parse --short HEAD)"
[ -f "$OUT/status.tsv" ] || { echo "capture produced no status.tsv in $OUT" >&2; exit 2; }

mkdir -p "$LOOP/proof"
PROOF="$LOOP/proof/base-proof.txt"

python3 - "$SPEC" "$OUT/status.tsv" "$BASE" "$PROOF" <<'PY'
import sys, re, pathlib

spec, status_path, base, proof_path = sys.argv[1:5]
text = pathlib.Path(spec).read_text()
status = {}
for line in pathlib.Path(status_path).read_text().splitlines():
    if line.strip():
        parts = line.split("\t")
        status[parts[0]] = parts[1] if len(parts) > 1 else ""

rows = []
for line in text.splitlines():
    m = re.match(r"^\|\s*(D\d+)\s*\|(.*)\|\s*$", line)
    if not m:
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 3:
        continue
    kind = cells[2].lower()
    if kind not in ("new", "guard"):
        continue          # not a DoD row (e.g. the evidence-plan table)
    rows.append((cells[0], kind))

if not rows:
    print("no DoD rows found", file=sys.stderr)
    sys.exit(2)

lines = [f"# Base proof — {base}", "",
         "Capture at the base commit, before implementation. `new` rows must be red here;",
         "`guard` rows must be green. A `new` row that is already green proves nothing.", "",
         "| row | kind | at base | expected | verdict |", "|---|---|---|---|---|"]
bad = 0
for rid, kind in rows:
    got = status.get(rid, "MISSING")
    want = "FAIL" if kind == "new" else "PASS"
    ok = got == want
    if not ok:
        bad += 1
    lines.append(f"| {rid} | {kind} | {got} | {want} | {'ok' if ok else 'MISMATCH'} |")

lines += ["", f"{len(rows) - bad}/{len(rows)} rows behave as declared."]
pathlib.Path(proof_path).write_text("\n".join(lines) + "\n")
print("\n".join(lines))
sys.exit(1 if bad else 0)
PY
rc=$?
echo
[ $rc -eq 0 ] && echo "base proof ok — $PROOF" || echo "base proof failed — see $PROOF" >&2
exit $rc

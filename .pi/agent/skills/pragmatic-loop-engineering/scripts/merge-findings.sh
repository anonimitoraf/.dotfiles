#!/usr/bin/env bash
# Combine the two parallel review passes into one findings file.
#
#   merge-findings.sh <out.json> <pass-a.json> <pass-b.json> [...]
#
# Both reviewers run at the same time on the same diff, so the round needs a single verdict.
# Merging is deliberately conservative:
#
#   - a DoD row counts as covered only if every pass that reported it said covered
#   - ids are renumbered F1.. in order, so the fixer and the nitpick list stay stable
#   - counts are recomputed from the merged findings, never averaged
#   - verdict is block if any blocker or major survives
#
# Exit 1 if any input is missing or unparseable — a silently missing pass would let a round pass
# on half a review.
set -uo pipefail

OUT=${1:?usage: merge-findings.sh <out.json> <a.json> <b.json> [...]}
shift
[ $# -ge 1 ] || { echo "merge-findings: no inputs" >&2; exit 2; }

python3 - "$OUT" "$@" <<'PY'
import json, sys

out_path, inputs = sys.argv[1], sys.argv[2:]
merged, coverage, passes = [], {}, []

for path in inputs:
    try:
        d = json.load(open(path))
    except Exception as e:
        print(f"merge-findings: cannot read {path}: {e}", file=sys.stderr)
        sys.exit(1)
    passes.append(d.get("pass") or path)
    for row in d.get("dod") or []:
        rid = row.get("id")
        if not rid:
            continue
        prev = coverage.get(rid)
        covered = bool(row.get("covered"))
        if prev is None:
            coverage[rid] = dict(row)
        else:
            # conservative: only covered if every pass that mentioned it says covered
            prev["covered"] = prev.get("covered", False) and covered
            if covered and not prev.get("test"):
                prev["test"] = row.get("test")
    for f in d.get("findings") or []:
        merged.append(f)

seen, deduped = set(), []
for f in merged:
    key = (f.get("kind"), f.get("location"), (f.get("claim") or "")[:60])
    if key in seen:
        continue
    seen.add(key)
    deduped.append(f)

order = {"blocker": 0, "major": 1, "nit": 2}
deduped.sort(key=lambda f: (order.get(f.get("severity"), 9), f.get("location") or ""))

for i, f in enumerate(deduped, 1):
    f["id"] = f"F{i}"

counts = {s: sum(f.get("severity") == s for f in deduped) for s in ("blocker", "major", "nit")}
result = {
    "passes": passes,
    "verdict": "block" if counts["blocker"] or counts["major"] else "pass",
    "counts": counts,
    "dod": [coverage[k] for k in sorted(coverage, key=lambda x: (len(x), x))],
    "findings": deduped,
}

with open(out_path, "w") as fh:
    json.dump(result, fh, indent=2)
open(out_path, "a").write("\n")

print(f"merged {len(passes)} pass(es): {counts['blocker']} blocker, {counts['major']} major, "
      f"{counts['nit']} nit · {len(result['dod'])} DoD row(s) · {out_path}")
PY

#!/usr/bin/env bash
# Findings utilities.
#
#   nitpicks.sh --filter <findings.json> [out.json]   blockers + majors only (for the fixer)
#   nitpicks.sh --nits   <findings.json ...> [--md]   deduped, re-checked nitpicks (for the human)
#   nitpicks.sh --count  <findings.json>              "blockers majors nits" for the round loop
#
# Dedupe key: location + normalised claim + kind. A nit whose location no longer differs from the
# base, or whose file is gone, is dropped — it was fixed incidentally while fixing majors, and
# reporting it anyway spends the human's attention for nothing.
set -uo pipefail

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; }

mode=${1:-}
case "$mode" in
  --filter)
    src=${2:?usage: --filter <findings.json> [out.json]}
    out=${3:-}
    python3 - "$src" "$out" <<'PY'
import json, sys
src, out = sys.argv[1], sys.argv[2]
d = json.load(open(src))
keep = [f for f in d.get("findings", [])
            if f.get("severity") in ("blocker", "major")
            and f.get("kind") != "evidence-gap"]
res = {
    "round": d.get("round"),
    "head": d.get("head"),
    "counts": {
        "blocker": sum(f["severity"] == "blocker" for f in keep),
        "major": sum(f["severity"] == "major" for f in keep),
        "nit": 0,
    },
    "findings": keep,
    "withheld": {"nits": len(d.get("findings", [])) - len(keep),
                 "note": "nits are batched for the human at the end"},
}
text = json.dumps(res, indent=2)
if out:
    open(out, "w").write(text + "\n")
    print(f"{len(keep)} blocker/major finding(s) → {out}")
else:
    print(text)
PY
    ;;
  --count)
    src=${2:?usage: --count <findings.json>}
    python3 - "$src" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
fs = d.get("findings", [])
print(sum(f.get("severity") == "blocker" for f in fs),
      sum(f.get("severity") == "major" for f in fs),
      sum(f.get("severity") == "nit" for f in fs))
PY
    ;;
  --nits)
    shift
    as_md=0
    files=()
    for a in "$@"; do
      [ "$a" = "--md" ] && { as_md=1; continue; }
      files+=("$a")
    done
    [ ${#files[@]} -gt 0 ] || { usage >&2; exit 2; }
    python3 - "$as_md" "${files[@]}" <<'PY'
import json, sys, re, subprocess, os

as_md = sys.argv[1] == "1"
files = sys.argv[2:]
seen, items = set(), []
for path in files:
    try:
        d = json.load(open(path))
    except Exception:
        continue
    for f in d.get("findings", []):
        if f.get("severity") != "nit":
            continue
        key = (f.get("location"), re.sub(r"\W+", " ", (f.get("claim") or "").lower()).strip(),
               f.get("kind"))
        if key in seen:
            continue
        seen.add(key)
        items.append(f)

def still_relevant(f):
    loc = f.get("location") or ""
    rel = loc.rsplit(":", 1)[0]
    if not rel:
        return True
    if not os.path.exists(rel):
        return False
    try:
        base = subprocess.run(["git", "merge-base", "HEAD", "HEAD~1"], capture_output=True,
                              text=True)
        if base.returncode != 0:
            return True
        out = subprocess.run(["git", "diff", "--quiet", base.stdout.strip(), "--", rel],
                             capture_output=True)
        return out.returncode != 0
    except Exception:
        return True

items = [f for f in items if still_relevant(f)]
items.sort(key=lambda f: (f.get("location") or "", f.get("id") or ""))

if as_md:
    if not items:
        print("_No nitpicks outstanding._")
    else:
        print("| id | location | note |")
        print("|---|---|---|")
        for f in items:
            note = (f.get("claim") or "").replace("|", "\\|")
            print(f"| {f.get('id')} | `{f.get('location')}` | {note} |")
else:
    json.dump({"nits": items, "count": len(items)}, sys.stdout, indent=2)
    print()
PY
    ;;
  *) usage; exit 2 ;;
esac

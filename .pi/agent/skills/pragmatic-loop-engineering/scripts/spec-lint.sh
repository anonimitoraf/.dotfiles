#!/usr/bin/env bash
# Is this spec ready to be shown to a human?
#
#   spec-lint.sh <slug|path> [--repo <path>]
#
# Mechanical, not a matter of taste. It checks that stage 1 actually finished: every requirement
# is proven somewhere, every edge case is owned by a DoD row or explicitly out of scope, every
# DoD row has an artifact and an evidence-plan line, every assumption carries a confidence, and
# no open question is left hanging.
#
# Words are part of it: prose-lint.sh runs over the spec too. Filler ("robust", "leverage") and
# vague quantities inside a requirement or a DoD row ("various", "appropriate", "etc.") are gaps,
# not style — a row you cannot act on is a row you cannot test.
#
# Exit 0 = ready to present. Exit 1 = not ready (each gap is printed). Exit 2 = cannot read.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ARG=${1:?usage: spec-lint.sh <slug|path> [--repo PATH]}
REPO=$(pwd)
shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

LOOP="$REPO/.pi/pragmatic-loop-engineering"
case "$ARG" in
  */*) SPEC=$ARG ;;
  *.md) SPEC="$LOOP/specs/$ARG" ;;
  *) SPEC="$LOOP/specs/$ARG.md" ;;
esac
[ -f "$SPEC" ] || { echo "no spec: $SPEC" >&2; exit 2; }

# Words are part of readiness, not decoration: prose-lint runs first and its verdict becomes one
# more gap below. A row full of "various"/"appropriate" is a row nobody can test.
PROSE_OUT=$("$HERE/prose-lint.sh" "$SPEC" 2>&1); PROSE_RC=$?

python3 - "$SPEC" "$PROSE_RC" "$PROSE_OUT" <<'PY'
import sys, re, pathlib

path = pathlib.Path(sys.argv[1])
prose_rc, prose_out = sys.argv[2], sys.argv[3]

text = path.read_text()
lines = text.splitlines()
low = text.lower()

problems, notes = [], []

def section(name):
    """Body of a '## name' section, up to the next '## '."""
    out, hit = [], False
    for line in lines:
        if re.match(r"^##\s+" + re.escape(name) + r"\s*$", line, re.I):
            hit = True
            continue
        if hit and re.match(r"^##\s+\S", line):
            break
        if hit:
            out.append(line)
    return out if hit else None

def table_rows(body):
    rows = []
    for line in body:
        if not line.strip().startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not cells or set(cells[0]) <= set("-: ") or cells[0].lower() in ("id", "row", "#"):
            continue
        rows.append(cells)
    return rows

required = ["Task", "Why", "Out of scope", "Requirements", "Definition of Done",
            "Edge cases", "Evidence plan", "Assumptions", "Interfaces",
            "Non-functional", "Severity contract", "Open questions"]
for name in required:
    if section(name) is None:
        problems.append(f"missing section: ## {name}")

# base commit
m = re.search(r"^base_commit:\s*`?([0-9a-f]{7,40})`?", text, re.M)
if not m:
    problems.append("missing or unresolved `base_commit:` (must be a real sha, not <BASE>)")

# placeholders that mean stage 1 is unfinished
for token in ("<BASE>", "<base>", "TODO", "TBD", "<fill", "FIXME"):
    if token in text:
        problems.append(f"placeholder left in the spec: {token}")

# requirements: numbered, and each says where it is proven
req = section("Requirements") or []
req_ids = []
for line in req:
    mm = re.match(r"^\s*[-*]\s*\*\*(R\d+)\*\*", line) or re.match(r"^\s*[-*]\s*(R\d+)\b", line)
    if not mm:
        continue
    rid = mm.group(1)
    req_ids.append(rid)
    if not re.search(r"→\s*(D\d+|manual|out of scope)", line):
        problems.append(f"{rid} does not say where it is proven (→ Dn / → manual / → out of scope)")
if not req_ids:
    problems.append("no numbered requirements (**R1** …)")

# DoD rows
dod = section("Definition of Done") or []
dod_ids, artifacts = [], {}
for cells in table_rows(dod):
    rid = cells[0]
    if not re.match(r"^D\d+$", rid):
        continue
    if len(cells) < 5:
        problems.append(f"{rid}: DoD row needs id | claim | kind | artifact | must show")
        continue
    claim, kind, artifact, must = cells[1], cells[2].lower(), cells[3], cells[4]
    dod_ids.append(rid)
    artifacts[rid] = artifact
    if kind not in ("new", "guard"):
        problems.append(f"{rid}: kind must be new or guard (got {cells[2]!r})")
    if not artifact or artifact in ("-", "—"):
        problems.append(f"{rid}: no artifact — a claim with no artifact is a wish")
    if not must or must in ("-", "—"):
        problems.append(f"{rid}: nothing says what the artifact must show")
if not dod_ids:
    problems.append("no DoD rows")
if len(set(dod_ids)) != len(dod_ids):
    problems.append("duplicate DoD ids")

# evidence plan covers every DoD row
ev = section("Evidence plan") or []
ev_ids = {cells[0] for cells in table_rows(ev) if re.match(r"^D\d+$", cells[0])}
for rid in dod_ids:
    if rid not in ev_ids:
        problems.append(f"{rid}: no evidence-plan line (harness + script + writes)")
for rid in sorted(ev_ids - set(dod_ids)):
    problems.append(f"{rid}: evidence planned for a DoD row that does not exist")

# edge cases are owned
edge = section("Edge cases") or []
edge_items = [l for l in edge if re.match(r"^\s*[-*]\s+\S", l)]
if not edge_items:
    problems.append("no edge cases — failure paths are where the bugs are")
for line in edge_items:
    if not re.search(r"→\s*(D\d+|out of scope)", line):
        problems.append(f"edge case not owned: {line.strip()[:70]}")

# assumptions carry confidence
asm = section("Assumptions") or []
asm_items = [l for l in asm if re.match(r"^\s*[-*]\s+\S", l)]
for line in asm_items:
    if "confidence:" not in line.lower():
        problems.append(f"assumption without confidence: {line.strip()[:70]}")

# open questions must be resolved
oq = section("Open questions") or []
oq_items = [l for l in oq if re.match(r"^\s*[-*]\s+\S", l)]
for line in oq_items:
    body = line.strip().lstrip("-* ").strip()
    if body.lower().startswith("none"):
        continue
    if "accepted:" in body.lower():
        continue
    problems.append(f"unresolved open question: {body[:70]}")

# non-empty sections that people like to leave as a stub
for name in ("Out of scope", "Interfaces", "Non-functional", "Severity contract"):
    body = section(name)
    if body is not None and not [l for l in body if l.strip() and not l.strip().startswith(">")]:
        problems.append(f"## {name} is empty")

if prose_rc != "0":
    worse = [l for l in prose_out.splitlines() if l.startswith("!")]
    problems.append("filler or vague wording — " + (worse[0].split(": ", 1)[-1] if worse else "")
                    + f" ({len(worse)} line(s); run scripts/prose-lint.sh {path})")

print(f"spec: {path}")
print(f"  requirements {len(req_ids)} · DoD {len(dod_ids)} · edge cases {len(edge_items)} · "
      f"assumptions {len(asm_items)}")
if problems:
    print(f"\nnot ready ({len(problems)}):")
    for p in problems:
        print(f"  - {p}")
    sys.exit(1)
print("\nready to present.")
PY

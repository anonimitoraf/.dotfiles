#!/usr/bin/env bash
# Render the human-facing proposal from the spec, in OpenSpec's shape.
#
#   proposal.sh <slug> [--repo PATH] [--print]
#
# The spec at specs/<slug>.md is the machine-readable source of truth: DoD rows, artifacts,
# severity contract, proofs. It is not a pleasant thing to approve — it is a table with a plan
# attached. So stage 1 presents an OpenSpec-style proposal instead:
#
#   ## Why · ## What Changes · ## Capabilities (new/modified) · ## Impact
#   ## ADDED|MODIFIED|REMOVED Requirements → ### Requirement: … → #### Scenario: … (WHEN/THEN)
#   ## Tasks
#
# rendered mechanically from the spec, so the two can never drift. Nothing is invented here: every
# requirement, scenario and impact line is a line that already exists in the spec. The appendix
# carries the parts OpenSpec has no slot for and a human still has to check — the DoD table with
# artifacts, the severity contract, the evidence plan.
#
# The output is presented with `spec-review.sh <slug> --present specs/<slug>.proposal.md`, which
# lints the *spec* and puts the *proposal* in front of the human.
set -uo pipefail

SLUG=${1:?usage: proposal.sh <slug> [--repo PATH] [--print]}
shift || true
REPO=$(pwd); PRINT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --print) PRINT=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

HERE=$(cd "$(dirname "$0")" && pwd)
cd "$REPO" || exit 2
LOOP=.pi/pragmatic-loop-engineering
SPEC="$LOOP/specs/$SLUG.md"
[ -f "$SPEC" ] || { echo "proposal: no spec at $SPEC" >&2; exit 2; }
OUT="$LOOP/specs/$SLUG.proposal.md"

python3 - "$SPEC" "$OUT" "$SLUG" <<'PY' || exit 1
import re, sys, pathlib

spec_path, out_path, slug = sys.argv[1], sys.argv[2], sys.argv[3]
text = pathlib.Path(spec_path).read_text()

# ---- parse the spec into its `## ` sections, keeping the raw body -----------------------------
title = ""
lines = text.splitlines()
if lines and lines[0].startswith("# "):
    title = lines[0][2:].strip()

sections, current, buf = {}, None, []
for line in lines:
    if line.startswith("## "):
        if current:
            sections[current] = "\n".join(buf).strip()
        current, buf = line[3:].strip(), []
    elif current:
        buf.append(line)
if current:
    sections[current] = "\n".join(buf).strip()


def body(name):
    """Section body without its HTML comment guidance."""
    raw = sections.get(name, "")
    return re.sub(r"<!--.*?-->", "", raw, flags=re.S).strip()


def paragraphs(name):
    out, keep = [], False
    for line in body(name).splitlines():
        if line.startswith(">"):
            continue
        out.append(line)
    txt = "\n".join(out).strip()
    return txt


reqs = []          # (id, text, proof)
for m in re.finditer(r"^-\s+\*\*(R\d+)\*\*\s*[—-]\s*(.+)$", body("Requirements"), re.M):
    rid, rest = m.group(1), m.group(2).strip()
    proof = ""
    pm = re.search(r"`?\s*→\s*(D\d+|manual|out of scope|seen by human)\s*`?\s*$", rest)
    if pm:
        proof = pm.group(1)
        rest = rest[: pm.start()].strip()
        # "`hello-world` → D1": stripping the arrow also ate the closing backtick
        if rest.count("`") % 2:
            rest += "`"
    reqs.append((rid, rest, proof))

rows = []          # (id, claim, kind, artifact, must_show)
for line in body("Definition of Done").splitlines():
    m = re.match(r"^\|\s*(D\d+)\s*\|", line)
    if not m:
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 5 or cells[2].lower() not in ("new", "guard"):
        continue
    rows.append((cells[0], cells[1], cells[2].lower(), cells[3], cells[4]))

edge = [l.strip() for l in body("Edge cases").splitlines() if l.strip().startswith("-")]
oos = [l.strip()[2:].strip() for l in body("Out of scope").splitlines() if l.strip().startswith("-")]
iface = [l.strip() for l in body("Interfaces").splitlines() if l.strip().startswith("-")]
nonfunc = [l.strip() for l in body("Non-functional").splitlines() if l.strip().startswith("-")]
assum = [l.strip() for l in body("Assumptions").splitlines() if l.strip().startswith("-")]
open_q = [l.strip() for l in body("Open questions").splitlines() if l.strip().startswith("-")]
open_q = [q for q in open_q if not re.fullmatch(r"-\s*none", q, re.I)]

base = ""
m = re.search(r"base_commit:\s*`?([0-9a-f]{7,40})", body("Base"))
if m:
    base = m.group(1)
cap = ""
m = re.search(r"^capability:\s*(\S+)", text, re.M)
if m:
    cap = m.group(1)
else:
    cap = slug

task = paragraphs("Task")
why = paragraphs("Why")

o = []
w = o.append

# ---- proposal ---------------------------------------------------------------------------------
w(f"# Change: {title or slug}")
w("")
w(f"> OpenSpec-style proposal, generated from `{spec_path}` — the spec is the source of truth,")
w("> this is the readable form of it. Annotate away; on approval the spec is what gets implemented.")
w(">")
w("> Each `#### Scenario` is one Definition-of-Done row: the claim is the WHEN, what the artifact")
w("> must show is the THEN. If a scenario reads like it proves nothing, the row it came from is weak.")
if base:
    w(f"> Base commit `{base[:12]}`.")
w("")

w("## Why")
w("")
w(why or task or "_not stated in the spec_")
w("")

w("## What Changes")
w("")
if reqs:
    for rid, rtext, proof in reqs:
        suffix = f" — proven by **{proof}**" if proof and proof.startswith("D") else \
                 (f" — {proof}" if proof else "")
        w(f"- **{rid}** {rtext}{suffix}")
else:
    w("- _the spec lists no requirements yet_")
w("")

w("## Capabilities")
w("")
w("### New Capabilities")
w("")
w(f"- `{cap}`: {task.splitlines()[0].strip() if task else (title or slug)}")
mod = [l for l in body("Modifications").splitlines() if l.strip().startswith("-")]
if mod:
    w("")
    w("### Modified Capabilities")
    w("")
    for l in mod:
        w(l)
w("")

w("## Impact")
w("")
if oos:
    w("**Out of scope, decided:** " + "; ".join(x.rstrip(".") for x in oos) + ".")
    w("")
if iface:
    w("**Must not change:**")
    w("")
    for l in iface:
        w(l)
    w("")
if nonfunc:
    w("**Non-functional:**")
    w("")
    for l in nonfunc:
        w(l)
    w("")
w(f"**Evidence harness:** `{'.pi/pragmatic-loop-engineering/evidence/run.sh'}` — one row per DoD entry below.")
w("")

# ---- delta ----------------------------------------------------------------------------------
guards = [r for r in rows if r[2] == "guard"]
news = [r for r in rows if r[2] == "new"]

if news:
    w("## ADDED Requirements")
    w("")
    by_req = {}
    for rid, rtext, proof in reqs:
        by_req.setdefault(proof, []).append((rid, rtext))
    for rid, claim, kind, art, must in news:
        owners = by_req.get(rid, [])
        w(f"### Requirement: {rid} — {claim}")
        w("")
        if owners:
            for r, t in owners:
                w(f"**{r}** — {t.rstrip('.')}.")
        else:
            w(claim[0].upper() + claim[1:] + ".")
        w("")
        w(f"> artifact `{art}` · must show: {must}")
        w("")
        w(f"#### Scenario: {claim}")
        w("")
        w(f"- **WHEN** {claim}")
        w(f"- **THEN** {must}")
        w("")

if guards:
    w("## MODIFIED Requirements — must stay true")
    w("")
    for rid, claim, kind, art, must in guards:
        w(f"### Requirement: {rid} — {claim}")
        w("")
        w("This behavior already holds and is a guard: the change must not break it.")
        w("")
        w(f"#### Scenario: {claim}")
        w("")
        w(f"- **WHEN** the change is in place")
        w(f"- **THEN** {must}")
        w("")

# ---- tasks ----------------------------------------------------------------------------------
w("## Tasks")
w("")
w("### 1. Tests, written and run red before any implementation")
w("")
for i, (rid, claim, kind, art, must) in enumerate(rows, 1):
    w(f"- [ ] 1.{i} Protect {rid} with a test that fails today; failure recorded in `proof/{rid}.txt`")
w("")
w("### 2. Implementation")
w("")
for i, (rid, rtext, proof) in enumerate(reqs, 1):
    w(f"- [ ] 2.{i} {rtext}")
w("")
w("### 3. Review and evidence")
w("")
w("- [ ] 3.1 One commit; every fix round amends it")
w("- [ ] 3.2 Independent review by a different model — defects and test integrity")
w("- [ ] 3.3 Evidence captured from the final commit into `runs/<sha>/`")
w("- [ ] 3.4 Human signs off on the evidence, not on a summary")
w("")

# ---- appendix --------------------------------------------------------------------------------
w("---")
w("")
w("## Appendix — what the spec adds to the proposal")
w("")
w("OpenSpec has no slot for these, and they are what a run is actually judged on.")
w("")
w("### Definition of Done")
w("")
w("| id | claim | kind | artifact | must show |")
w("|---|---|---|---|---|")
for rid, claim, kind, art, must in rows:
    w(f"| {rid} | {claim} | {kind} | {art} | {must} |")
w("")
if edge:
    w("### Edge cases")
    w("")
    for l in edge:
        w(l)
    w("")
sev = body("Severity contract")
if sev:
    w("### Severity contract")
    w("")
    w(sev)
    w("")
ev = body("Evidence plan")
if ev:
    w("### Evidence plan")
    w("")
    ev = re.sub(r"\nthe harness is written now.*?\n", "\n", ev, flags=re.I)
    w(ev)
    w("")
testint = body("Test-integrity requirements")
if testint:
    w("### Test-integrity requirements")
    w("")
    w(testint)
    w("")
if assum:
    w("### Assumptions and resolved decisions")
    w("")
    for l in assum:
        w(l)
    w("")
w("### Open questions")
w("")
if open_q:
    w("**These must be resolved before approval:**")
    w("")
    for q in open_q:
        w(q)
else:
    w("- none — every ambiguity was answered before this proposal was written")
w("")

pathlib.Path(out_path).write_text("\n".join(o) + "\n")
print(f"wrote {out_path} ({len(rows)} DoD rows, {len(reqs)} requirements)")
PY

# The proposal is the readable form, so it gets the same standard as everything else. Warnings,
# not a gate: the spec already had to pass spec-lint to get here.
if [ -x "$HERE/prose-lint.sh" ]; then
  "$HERE/prose-lint.sh" --warn "$OUT" 2>&1 | tail -4 >&2 || true
fi

if [ "$PRINT" -eq 1 ]; then
  cat "$OUT"
fi

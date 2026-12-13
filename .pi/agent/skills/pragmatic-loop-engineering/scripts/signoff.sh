#!/usr/bin/env bash
# Stage 10: render the sign-off page.
#
#   signoff.sh <slug> [--repo <path>] [--present]
#
#   --present   after rendering, put the page in Plannotator and block for the decision.
#               That is the sign-off: an artifact, not a "looks good" in chat.
#
# One page, written for a human who has thirty minutes and did not write the code:
#   - every DoD row, its artifact, and whether the capture passed
#   - the failing-first proof for each row (or the fact that it is missing)
#   - the base-commit proof (which rows were red before the work)
#   - the round history and the final commit
#   - the deduped nitpick list, for a batched decision
#
# Every path on the page is an absolute link. A browser refuses to navigate an `http(s)` page to a
# `file://` URL, so by default the repo is served read-only over HTTP (scripts/serve-artifacts.sh,
# bound to 127.0.0.1 and mapped onto the tailnet when tailscale is present) and the links point at
# that copy. Set `PL_LINK_MODE=file` to keep plain `file://` links — useful when the page will be
# read in an editor rather than a browser.
set -uo pipefail

SLUG=${1:?usage: signoff.sh <slug> [--repo PATH]}
REPO=$(pwd); PRESENT=0
shift || true
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --present) PRESENT=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

HERE=$(cd "$(dirname "$0")" && pwd)
cd "$REPO" || exit 2
LOOP=.pi/pragmatic-loop-engineering
SPEC="$LOOP/specs/$SLUG.md"
[ -f "$SPEC" ] || { echo "no spec: $SPEC" >&2; exit 2; }

SHA=$(git rev-parse HEAD)
BASE=$(sed -n 's/^base_commit:[[:space:]]*//p' "$SPEC" | head -1 | tr -d ' `')
# The worktree start is what the deliverable's commits are counted from; base_commit is the
# behavioural baseline a human recorded at stage 1. They differ when the spec and harness were
# committed after that record, which is the normal case.
START="$BASE"
[ -f "$LOOP/state/start.sha" ] && START=$(cat "$LOOP/state/start.sha")
OUT="$LOOP/signoff.md"
RUNS="$LOOP/runs/$SHA"
# Absolute root for file:// links. The page is read in a browser or Plannotator, so a relative
# path is a dead end and an absolute one is one click.
ROOT=$(cd "$REPO" && pwd -P)
link() {   # $1 = path relative to the repo (or absolute), $2 = label (default: basename)
  local p=$1 label=${2:-}
  case "$p" in /*) ;; *) p="$ROOT/$p" ;; esac
  [ -n "$label" ] || label=$(basename "$p")
  printf '[%s](file://%s)' "$label" "$p"
}

mapfile -t findings_files < <(ls -1 "$LOOP/findings/"*.json 2>/dev/null \
  | grep -vE '\.(fix|defect|test-integrity|preflight)\.json$' | sort -V)
NITS=$("$HERE/nitpicks.sh" --nits "${findings_files[@]}" --md 2>/dev/null || echo "_no findings recorded_")

{
  echo "# Sign-off: $SLUG"
  echo
  echo "Everything below is either an artifact you can open or a number you can check."
  echo "Nothing has been pushed. Approving this page is the merge decision."
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| final commit | \`$SHA\` |"
  echo "| base commit | \`$BASE\` |"
  echo "| commits in this deliverable | $(git rev-list --count "$START"..HEAD) |"
  echo "| evidence directory | $(link "$RUNS" "$RUNS/") |"
  echo "| captured at this commit | $([ -d "$RUNS" ] && echo yes || echo '**no — capture is missing or stale**') |"
  echo
  echo "## Definition of done"
  echo
  python3 - "$SPEC" "$RUNS" "$ROOT" "$LOOP" <<'PY'
import sys, re, pathlib
spec, runs, root, loop = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3], sys.argv[4]
text = pathlib.Path(spec).read_text()
status = {}
sf = runs / "status.tsv"
if sf.exists():
    for line in sf.read_text().splitlines():
        if line.strip():
            p = line.split("\t")
            status[p[0]] = (p[1], p[2] if len(p) > 2 else "")
print("| id | claim | artifact | capture | must show |")
print("|---|---|---|---|---|")
for line in text.splitlines():
    m = re.match(r"^\|\s*(D\d+)\s*\|", line)
    if not m:
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 5 or cells[2].lower() not in ("new", "guard"):
        continue
    rid, claim, _kind, art, must = cells[0], cells[1], cells[2], cells[3], cells[4]
    verdict, detail = status.get(rid, ("MISSING", ""))
    art_cell = ", ".join(f"[{p.rsplit('/', 1)[-1]}](file://{root}/{loop}/{p.replace('<sha>', runs.name)})"
                         for p in re.split(r"\s*\+\s*", art.replace("`", "")) if p.strip()) or art
    mark = {"PASS": "PASS", "FAIL": f"**FAIL** — {detail}", "MISSING": "**MISSING**"}.get(verdict, verdict)
    print(f"| {rid} | {claim} | {art_cell} | {mark} | {must} |")
PY
  echo
  echo "## Was there a test, and did it fail first?"
  echo
  echo "| row | failing-first proof |"
  echo "|---|---|"
  for f in "$SPEC"; do :; done
  python3 - "$SPEC" <<'PY'
import sys, re, pathlib
text = pathlib.Path(sys.argv[1]).read_text()
for line in text.splitlines():
    m = re.match(r"^\|\s*(D\d+)\s*\|", line)
    if not m:
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 3 or cells[2].lower() not in ("new", "guard"):
        continue
    rid = cells[0]
    proof = pathlib.Path(f".pi/pragmatic-loop-engineering/proof/{rid}.txt")
    if proof.exists() and proof.stat().st_size > 20:
        first = [l for l in proof.read_text().splitlines() if l.strip()][:1]
        print(f"| {rid} | [{proof.name}](file://{proof.resolve()}) — {first[0][:80] if first else ''} |")
    else:
        print(f"| {rid} | **no recorded failing run** |")
PY
  echo
  echo "## Base-commit proof"
  echo
  if [ -f "$LOOP/proof/base-proof.txt" ]; then
    sed -n '5,40p' "$LOOP/proof/base-proof.txt"
  else
    echo "_not recorded — the base proof was never run for this deliverable_"
  fi
  echo
  echo "## Rounds"
  echo
  echo "| round | blockers | majors | nits | findings |"
  echo "|---|---|---|---|---|"
  for f in "${findings_files[@]}"; do
    r=$(basename "$f" .json)
    read -r b m n < <("$HERE/nitpicks.sh" --count "$f")
    echo "| $r | $b | $m | $n | [\`$(basename "$f")\`](file://$ROOT/$f) |"
  done
  [ ${#findings_files[@]} -eq 0 ] && echo "| — | — | — | — | no rounds recorded |"
  echo
  echo "## Nitpicks — your call, in one batch"
  echo
  echo "$NITS"
  echo
  echo "## Everything else you may want to open"
  echo
  echo "| artifact | link |"
  echo "|---|---|"
  for f in "$RUNS"/*; do
    [ -e "$f" ] || continue
    case "$(basename "$f")" in status.tsv|index.md) continue ;; esac
    echo "| captured output | $(link "$f") |"
  done
  [ -f "$RUNS/index.md" ] && echo "| evidence index | $(link "$RUNS/index.md") |"
  echo "| the spec | $(link "$SPEC") |"
  echo "| this page | $(link "$OUT") |"
  for f in "$LOOP"/findings/*.json; do
    [ -e "$f" ] || continue
    echo "| review $([ -n "$f" ] && basename "$f") | $(link "$f") |"
  done
  for f in "$LOOP"/logs/*.log; do
    [ -e "$f" ] || continue
    echo "| log $([ -n "$f" ] && basename "$f") | $(link "$f") |"
  done
  echo
  echo "## What signing off means"
  echo
  echo "You are approving commit \`$SHA\`. If anything changes after this, the commit is amended,"
  echo "the SHA changes, and this page is stale — capture again rather than signing an old one."
  echo
  echo "Approving happens in Plannotator, on this page. A \"looks good\" in chat is not a sign-off;"
  echo "the decision is written to \`$LOOP/signoff.decision.json\` and the loop does not merge without it."
} > "$OUT"

# --- make the links clickable ------------------------------------------------------------------
# A browser will not follow a file:// link from a page it loaded over http, which is exactly how
# this page is read in Plannotator. Serve the repo and point the same links at the served copy.
if [ "${PL_LINK_MODE:-serve}" != "file" ] && [ -x "$HERE/serve-artifacts.sh" ]; then
  if BASE_URL=$("$HERE/serve-artifacts.sh" --repo "$REPO"); then
    python3 - "$OUT" "$ROOT" "$BASE_URL" <<'PY'
import pathlib, sys
page, root, base = sys.argv[1], sys.argv[2], sys.argv[3]
p = pathlib.Path(page)
text = p.read_text().replace(f"file://{root}/", f"{base}/")
note = (
    "> **Opening the artifacts.** Every link is served over HTTP from this machine at\n"
    f"> `{base}/`, because a browser will not follow a `file:///` link from a page it loaded\n"
    "> over http. Images, videos and text open in a new tab. If a link stops answering, restart\n"
    "> the server from the repo root with the skill's `serve-artifacts.sh --repo .`.\n"
)
lines = text.splitlines()
if lines and lines[0].startswith("# "):
    lines = lines[:1] + ["", note] + lines[1:]
else:
    lines = [note] + lines
p.write_text("\n".join(lines) + "\n")
print(f"signoff: {text.count(base + '/')} links served from {base}/")
PY
  else
    echo "signoff: could not serve the artifacts — the page keeps file:// links, which a browser" >&2
    echo "         will not open from an http page. Run scripts/serve-artifacts.sh --repo ." >&2
  fi
fi

echo "wrote $OUT"
echo
sed -n '1,12p' "$OUT"

if [ "$PRESENT" -eq 1 ]; then
  echo
  echo "opening Plannotator — annotate, then approve or refuse. This blocks until you decide."
  exec "$HERE/spec-review.sh" "$OUT" --no-lint --title "sign-off: $SLUG"
fi

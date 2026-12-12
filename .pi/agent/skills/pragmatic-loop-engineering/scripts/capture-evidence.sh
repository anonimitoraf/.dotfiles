#!/usr/bin/env bash
# Stage 9 (and S5): capture evidence from the current commit into a directory named after it.
#
#   capture-evidence.sh <slug> [--repo <path>] [--check-only] [--base]
#
#   --check-only  verify an existing runs/<sha>/ instead of capturing
#   --base        capture into runs/base-<short sha>/ for the stage-1 proof of determinism
#   --preflight   capture into runs/preflight-<short sha>/ for the cheap gate before a review
#
# Rules this enforces, because they are the ones that get skipped:
#   - the tree must be committed. Evidence for uncommitted code is evidence of nothing, and the
#     directory name would be a lie.
#   - runs/<sha>/ is created empty, so nothing stale can be mistaken for this run's output.
#   - every DoD row in the spec must have a status line and its artifacts must exist.
#
# Exit 0 = all rows PASS and every artifact present. Exit 1 = something is missing or red.
set -uo pipefail

SLUG=""
REPO=$(pwd)
MODE="capture"
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --check-only) MODE=check; shift ;;
    --base) MODE=base; shift ;;
    --preflight) MODE=preflight; shift ;;
    -*) echo "unknown flag: $1" >&2; exit 2 ;;
    *) SLUG=$1; shift ;;
  esac
done

LOOP="$REPO/.pi/pragmatic-loop-engineering"
[ -d "$LOOP" ] || { echo "no .pi/pragmatic-loop-engineering/ in $REPO — run init.sh first" >&2; exit 2; }

if [ -z "$SLUG" ]; then
  SLUG=$(find "$LOOP/specs" -maxdepth 1 -name '*.md' ! -name '*.decision.md' 2>/dev/null | head -1 | xargs -r basename | sed 's/\.md$//')
fi
SPEC="$LOOP/specs/$SLUG.md"
[ -f "$SPEC" ] || { echo "no spec: $SPEC" >&2; exit 2; }

git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || { echo "not a git repo: $REPO" >&2; exit 2; }
SHA=$(git -C "$REPO" rev-parse HEAD)

case "$MODE" in
  base)      OUT="$LOOP/runs/base-$(git -C "$REPO" rev-parse --short HEAD)" ;;
  preflight) OUT="$LOOP/runs/preflight-$(git -C "$REPO" rev-parse --short HEAD)" ;;
  *)         OUT="$LOOP/runs/$SHA" ;;
esac

if [ "$MODE" != check ]; then
  # Everything under .pi/ is the loop's own bookkeeping (and Pi's project config). It is not
  # the code under review, so it does not make the tree dirty — but nothing else may be staged
  # or unstaged, because evidence is bound to a commit.
  dirty=$(git -C "$REPO" status --porcelain | grep -vE '^.. \.pi/' || true)
  if [ -n "$dirty" ]; then
    echo "refusing to capture: the tree is not committed." >&2
    echo "evidence is bound to a commit; commit (or amend) first. Uncommitted:" >&2
    printf '%s\n' "$dirty" | sed 's/^/  /' >&2
    exit 1
  fi

  RUN="$LOOP/evidence/run.sh"
  [ -x "$RUN" ] || { echo "no executable harness: $RUN" >&2; exit 2; }

  rm -rf "$OUT"
  mkdir -p "$OUT"
  echo "capturing into $OUT"
  ( cd "$REPO" && PL_OUT_DIR="$OUT" PL_SHA="$SHA" "$RUN" "$OUT" ) || true
  : > "$OUT/status.tsv.keep" 2>/dev/null
  [ -f "$OUT/status.tsv" ] || : > "$OUT/status.tsv"
else
  [ -d "$OUT" ] || { echo "nothing captured at $OUT" >&2; exit 2; }
fi

exec python3 - "$SPEC" "$OUT" "$SHA" <<'PY'
import sys, os, re, pathlib

spec_path, out_dir, sha = sys.argv[1], sys.argv[2], sys.argv[3]
out = pathlib.Path(out_dir)
text = pathlib.Path(spec_path).read_text()

# DoD table rows: | D1 | claim | kind | artifact | must show |
rows = {}
for line in text.splitlines():
    m = re.match(r"^\|\s*(D\d+)\s*\|(.*)\|\s*$", line)
    if not m:
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 4:
        continue
    rid = cells[0]
    kind = cells[2].lower() if len(cells) > 2 else ""
    if kind not in ("new", "guard"):
        continue          # not a DoD row (e.g. the evidence-plan table)
    artifacts = cells[3] if len(cells) > 3 else ""
    rows[rid] = artifacts

if not rows:
    print("no DoD rows found in the spec (expected a | D1 | ... | table)", file=sys.stderr)
    sys.exit(2)

status = {}
status_file = out / "status.tsv"
if status_file.exists():
    for line in status_file.read_text().splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        status[parts[0]] = (parts[1] if len(parts) > 1 else "", parts[2] if len(parts) > 2 else "")

def artifacts_for(raw):
    raw = raw.replace("<sha>", sha).replace("`", "")
    found = []
    for piece in re.split(r"[+,]|\band\b", raw):
        piece = piece.strip().strip(".").strip()
        if not piece or (" " in piece and "/" not in piece):
            continue
        if piece.startswith("runs/"):
            # runs/<sha>/x.png and runs/base-<sha>/x.png both live directly in the out dir
            rest = piece.split("/", 1)[1]
            if "/" in rest:
                rest = rest.split("/", 1)[1]
            candidate = out / rest
        else:
            candidate = out / os.path.basename(piece)
        if candidate.name:
            found.append(candidate)
    return found

problems = []
fail = 0
print()
print(f"{'row':<5} {'verdict':<8} artifacts")
print("-" * 60)
for rid, raw in rows.items():
    verdict, detail = status.get(rid, ("MISSING", "no status.tsv line"))
    arts = artifacts_for(raw)
    missing = [a for a in arts if not a.exists()]
    names = ", ".join(a.name for a in arts) or "(none declared)"
    print(f"{rid:<5} {verdict:<8} {names}{'  [' + detail + ']' if detail else ''}")
    if verdict not in ("PASS", "FAIL"):
        problems.append(f"{rid}: no status line ({detail})")
        fail += 1
    elif verdict == "FAIL":
        problems.append(f"{rid}: FAIL {detail}")
        fail += 1
    for a in missing:
        problems.append(f"{rid}: missing artifact {a.name}")
        fail += 1

# Any captured file nobody claimed is worth knowing about, but not a failure.
declared = {a.name for raw in rows.values() for a in artifacts_for(raw)}
extra = sorted(p.name for p in out.glob("*") if p.is_file() and p.name not in declared
               and p.name not in {"status.tsv", "index.md"})

index = out / "index.md"
with index.open("w") as f:
    f.write(f"# Evidence — {sha}\n\n")
    f.write(f"Captured into `{out.name}/`. Every file here was produced by this run.\n\n")
    f.write("| row | verdict | artifact |\n|---|---|---|\n")
    for rid, raw in rows.items():
        verdict, detail = status.get(rid, ("MISSING", ""))
        arts = artifacts_for(raw)
        links = "<br>".join(f"[{a.name}]({a.name})" for a in arts if a.exists()) or "—"
        f.write(f"| {rid} | {verdict}{' — ' + detail if detail else ''} | {links} |\n")
    if extra:
        f.write("\nUnclaimed files: " + ", ".join(f"`{e}`" for e in extra) + "\n")
    f.write(f"\nFinal commit: `{sha}`\n")

print()
if problems:
    print(f"{fail} problem(s):")
    for p in problems:
        print("  -", p)
    sys.exit(1)
print(f"all {len(rows)} rows PASS — {index}")
PY

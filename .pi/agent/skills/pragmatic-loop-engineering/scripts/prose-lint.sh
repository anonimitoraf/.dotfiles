#!/usr/bin/env bash
# Flag the words that make a document sound finished while saying nothing.
#
#   prose-lint.sh <file.md> [...] [--warn] [--strict] [--quiet]
#   prose-lint.sh --claims <findings.json> [...]
#
# Run it on the spec (spec-lint does), on a generated proposal, and on the findings a reviewer
# writes: a claim that hedges is a claim the fixer cannot act on.
#
# Three tiers, because not every soft word is a defect:
#
#   filler  — means nothing, always cut. "robust", "seamless", "leverage", "in order to".
#             Fails the run.
#   vague   — an unmeasured quantity. "various", "appropriate", "etc.", "as needed". Fatal in a
#             requirement or a DoD row, tolerable in prose. Fails only with --strict, or on a
#             line that is a requirement/row.
#   weak    — filler-lite: "very", "simply", "basically". Reported, never fatal.
#
# Inline code and fenced blocks are stripped first, so a function called `simpleThing` or a log
# line quoting "robust" is not flagged. This is not a spelling test: the point is that a reader
# can act on every sentence, and vagueness is what stops them.
#
# Exit: 0 clean (or --warn), 1 something to fix, 2 usage.
set -uo pipefail

WARN=0; QUIET=0; CLAIMS=0; FILES=()
for a in "$@"; do
  case "$a" in
    --warn) WARN=1 ;;
    --strict) STRICT=1 ;;
    --quiet) QUIET=1 ;;
    --claims) CLAIMS=1 ;;
    -*) echo "prose-lint: unknown flag $a" >&2; exit 2 ;;
    *) FILES+=("$a") ;;
  esac
done
[ ${#FILES[@]} -gt 0 ] || { echo "usage: prose-lint.sh <file.md> [...] | --claims <findings.json>" >&2; exit 2; }

PL_STRICT=${STRICT:-0} PL_WARN=$WARN PL_QUIET=$QUIET PL_CLAIMS=$CLAIMS \
python3 - "${FILES[@]}" <<'PY'
import json, os, re, sys

STRICT = os.environ.get("PL_STRICT") == "1"
WARN = os.environ.get("PL_WARN") == "1"
QUIET = os.environ.get("PL_QUIET") == "1"
CLAIMS = os.environ.get("PL_CLAIMS") == "1"

FILLER = {
    "comprehensive": "say what it covers",
    "robust": "say which failure it survives",
    "seamless": "say what the user does not have to do",
    "seamlessly": "say what the user does not have to do",
    "leverage": "use", "leverages": "uses",
    "utilize": "use", "utilizes": "uses", "utilization": "use",
    "facilitate": "help / let",
    "delve": "look at",
    "myriad": "many", "plethora": "many",
    "holistic": "say which parts",
    "synergy": "cut the sentence", "paradigm": "cut the sentence",
    "empower": "let", "unlock": "enable / allow",
    "elevate": "improve — then say how",
    "effortless": "say what it removes",
    "cutting-edge": "say the version", "state-of-the-art": "say the version",
    "best-in-class": "say the number", "world-class": "say the number",
    "game-changer": "cut the sentence",
    "in order to": "to",
    "it is important to note": "cut", "it should be noted": "cut", "please note": "cut",
    "needless to say": "cut", "at the end of the day": "cut",
    "when it comes to": "for / about", "in terms of": "for / about",
    "a variety of": "the actual list", "as well as": "and",
    "in the event that": "if", "prior to": "before", "subsequent to": "after",
}

VAGUE = {
    "various": "which ones", "several": "how many", "numerous": "how many",
    "some": "which ones", "many": "how many", "few": "how many",
    "appropriate": "which value / which behavior", "appropriately": "which value / which behavior",
    "as needed": "under which condition", "as necessary": "under which condition",
    "if necessary": "under which condition",
    "etc": "finish the list", "and so on": "finish the list", "and/or": "pick one",
    "should probably": "will / will not",
    "might": "will / will not — or say it is unknown",
    "may": "will / will not — or say it is unknown",
    "seems": "is / is not", "appears": "is / is not",
    "likely": "say how likely, or drop it",
    "possibly": "say the condition", "arguably": "cut",
    "reasonable": "which rule", "properly": "which check", "correctly": "which check",
    "handle": "say what happens", "handles": "say what happens",
    "support": "say which input, which output", "supports": "say which input, which output",
}

WEAK = {w: "" for w in ("very", "quite", "really", "basically", "essentially", "actually",
                        "simply", "just", "obviously", "clearly", "of course", "note that",
                        "keep in mind")}

PATTERNS = [(p, p in FILLER, p in VAGUE,
             re.compile(r"(?<![\w`-])" + re.escape(p) + r"(?![\w`-])", re.I))
            for p in sorted(list(FILLER) + list(VAGUE) + list(WEAK), key=len, reverse=True)]

ROW = re.compile(r"^\|\s*D\d+\s*\||^\s*-\s*\*\*R\d+\*\*")

hits, fatal_total = [], 0


def pairs_for(path):
    """(label, text) pairs: lines of a document, or the claim/fix strings of a findings file."""
    if CLAIMS:
        try:
            d = json.load(open(path))
        except Exception as e:
            print(f"prose-lint: {path}: {e}", file=sys.stderr)
            return []
        out = []
        for f in d.get("findings") or []:
            if f.get("severity") == "nit":
                continue
            for field in ("claim", "fix"):
                v = (f.get(field) or "").strip()
                if v:
                    out.append((f'{path} {f.get("id")}.{field}', v))
        return out

    try:
        text = open(path, errors="replace").read()
    except OSError as e:
        print(f"prose-lint: {e}", file=sys.stderr)
        return []

    out, fence = [], False
    for i, raw in enumerate(text.splitlines(), 1):
        if raw.strip().startswith("```"):
            fence = not fence
            continue
        if fence or not raw.strip():
            continue
        out.append((f"{path}:{i}", re.sub(r"`[^`]*`", "", raw)))
    return out


for path in sys.argv[1:]:
    for label, line in pairs_for(path):
        is_row = bool(ROW.search(line))
        for phrase, is_filler, is_vague, pat in PATTERNS:
            m = pat.search(line)
            if not m:
                continue
            if is_filler:
                tier, hint = "filler", FILLER[phrase]
            elif is_vague:
                tier, hint = "vague", VAGUE[phrase]
            else:
                tier, hint = "weak", "cut it"
            # A vague claim is a defect in a finding: the fixer cannot act on "seems wrong".
            fatal = tier == "filler" or (tier == "vague" and (STRICT or is_row or CLAIMS))
            hits.append((label, tier, m.group(0), hint, fatal))
            fatal_total += 1 if fatal else 0

if not hits:
    if not (QUIET or WARN):
        print("prose: clean")
    sys.exit(0)

for label, tier, word, hint, fatal in hits:
    print(("! " if fatal else "· ") + f"{label}: {tier} “{word}”" + (f" → {hint}" if hint else ""))

print(f"\n{len(hits)} hit(s), {fatal_total} worth fixing before a reviewer sees this.")
sys.exit(0 if WARN else (1 if fatal_total else 0))
PY

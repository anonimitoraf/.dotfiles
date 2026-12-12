#!/usr/bin/env bash
# Read or write the global pragmatic-loop-engineering config.
#
#   config.sh get reviewerModel      # prints value, exit 1 if unset/null/empty
#   config.sh get implementerModel
#   config.sh get maxRounds          # fix-round budget offered at the start of a run (default 1)
#   config.sh set reviewerModel X
#   config.sh path
#   config.sh all
#
# Stage 1 calls `get reviewerModel`; when it fails the agent asks the human once, then `set`.
set -uo pipefail

CFG="${PRAGMATIC_LOOP_CONFIG:-$HOME/.config/pragmatic-loop-engineering/config.json}"

have_jq() { command -v jq >/dev/null 2>&1; }

ensure() {
  mkdir -p "$(dirname "$CFG")"
  [ -f "$CFG" ] || printf '{}\n' > "$CFG"
}

get() {
  local key=$1 val
  [ -f "$CFG" ] || return 1
  if have_jq; then
    val=$(jq -r --arg k "$key" '.[$k] // empty' "$CFG" 2>/dev/null)
  else
    val=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2]) or "")' "$CFG" "$key" 2>/dev/null)
  fi
  [ -n "$val" ] || return 1
  [ "$val" = "null" ] && return 1
  printf '%s\n' "$val"
}

set_key() {
  local key=$1 val=$2 tmp
  ensure
  tmp=$(mktemp)
  if have_jq; then
    jq --arg k "$key" --arg v "$val" '.[$k] = $v' "$CFG" > "$tmp" || { rm -f "$tmp"; return 1; }
  else
    python3 - "$CFG" "$key" "$val" > "$tmp" <<'PY'
import json, sys
path, key, val = sys.argv[1], sys.argv[2], sys.argv[3]
d = json.load(open(path))
d[key] = val
json.dump(d, sys.stdout, indent=2)
sys.stdout.write("\n")
PY
  fi
  mv "$tmp" "$CFG"
  chmod 600 "$CFG"
}

case "${1:-}" in
  path) printf '%s\n' "$CFG" ;;
  all)  [ -f "$CFG" ] && cat "$CFG" || echo '{}' ;;
  get)  [ $# -eq 2 ] || { echo "usage: config.sh get <key>" >&2; exit 2; }
        get "$2" || { echo "unset: $2" >&2; exit 1; } ;;
  set)  [ $# -eq 3 ] || { echo "usage: config.sh set <key> <value>" >&2; exit 2; }
        set_key "$2" "$3" || exit 1
        echo "set $2 = $3 in $CFG" ;;
  *)    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

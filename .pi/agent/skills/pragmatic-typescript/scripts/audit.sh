#!/usr/bin/env bash
# audit.sh — read-only summary of a TypeScript project. Writes nothing, installs nothing.
#
#   scripts/audit.sh [dir]        (default: .)
#
# Prints: compiler version, resolved tsconfig, strict-family flags that are off, project archetype,
# which linter is installed, and counts of the constructs this skill bans. Detection only — it never
# recommends adding a tool.

set -uo pipefail

DIR="${1:-.}"
if [ ! -d "$DIR" ]; then
  echo "audit: no such directory: $DIR" >&2
  exit 2
fi
cd "$DIR" || exit 2

TS_FILES=()
while IFS= read -r f; do TS_FILES+=("$f"); done < <(
  find . \( -name node_modules -o -name .git -o -name dist -o -name build -o -name out \
            -o -name coverage -o -name .next -o -name .turbo -o -name .wrangler \) -prune -o \
       -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.mts' -o -name '*.cts' \) -print 2>/dev/null
)

count_in() { # count_in <extended-regex>
  local n=0 f c
  for f in "${TS_FILES[@]:-}"; do
    [ -n "$f" ] || continue
    c="$(grep -E -c -- "$1" "$f" 2>/dev/null)"
    c="${c:-0}"
    case "$c" in ''|*[!0-9]*) c=0 ;; esac
    n=$((n + c))
  done
  printf '%s' "$n"
}

# ---------------------------------------------------------------- compiler
echo "== environment ==============================================="
TSC_BIN=""
for candidate in node_modules/.bin/tsc node_modules/typescript/bin/tsc; do
  if [ -x "$candidate" ] || [ -f "$candidate" ]; then TSC_BIN="$candidate"; break; fi
done

if [ -n "$TSC_BIN" ] && [ -x "$TSC_BIN" ]; then
  TSC_VERSION="$("$TSC_BIN" --version 2>/dev/null | head -1)"
  printf '%-22s %s\n' "typescript" "${TSC_VERSION:-unknown}"
elif [ -f node_modules/typescript/package.json ]; then
  printf '%-22s %s\n' "typescript" "$(grep -m1 '"version"' node_modules/typescript/package.json | cut -d'"' -f4)"
else
  printf '%-22s %s\n' "typescript" "not installed locally"
fi

TS_CONFIG=""
if [ -f tsconfig.json ]; then TS_CONFIG="tsconfig.json"
elif [ -f tsconfig.base.json ]; then TS_CONFIG="tsconfig.base.json"
fi
printf '%-22s %s\n' "tsconfig" "${TS_CONFIG:-none found}"
printf '%-22s %s\n' "source files" "${#TS_FILES[@]}"

# ---------------------------------------------------------------- archetype
echo
echo "== archetype =================================================="
if [ -f package.json ]; then
  PKG="$(cat package.json)"
json_value() { # json_value <key> — first "key": "value" in package.json
  grep -E -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" package.json 2>/dev/null | head -1 | sed -E 's/.*:[[:space:]]*"([^"]*)"/\1/'
}
  printf '%-22s %s\n' "type" "$(json_value type)"
  has() { grep -q "\"$1\"" package.json 2>/dev/null && echo yes || echo no; }
  printf '%-22s %s\n' "exports/types" "$(has exports)/$(has types)"
  printf '%-22s %s\n' "bin" "$(has bin)"
  printf '%-22s %s\n' "workspaces" "$(has workspaces)"
  printf '%-22s %s\n' "next" "$(has next)"
  printf '%-22s %s\n' "wrangler" "$(has wrangler)"
else
  echo "no package.json — probably a script or a bare tsconfig sandbox"
fi
if [ -f next.config.ts ] || [ -f next.config.js ] || [ -f next.config.mjs ]; then
  printf '%-22s %s\n' "next.config" present
fi
if ls wrangler.toml wrangler.jsonc wrangler.json >/dev/null 2>&1; then
  printf '%-22s %s\n' "wrangler config" present
fi

# ---------------------------------------------------------------- strict flags
echo
echo "== compiler options ==========================================="
if [ -n "$TSC_BIN" ] && [ -x "$TSC_BIN" ] && [ -n "$TS_CONFIG" ]; then
  SHOWN="$("$TSC_BIN" --showConfig 2>/dev/null)"
else
  SHOWN="$(cat "$TS_CONFIG" 2>/dev/null)"
fi

flag_state() { # flag_state <name>
  local line
  line="$(printf '%s\n' "$SHOWN" | grep -E "\"$1\"\s*:" | head -1)"
  if [ -z "$line" ]; then printf 'unset'; else
    printf '%s' "$line" | grep -q 'true' && printf 'on' || printf 'off'
  fi
}

OFF=()
for f in strict noUncheckedIndexedAccess exactOptionalPropertyTypes noImplicitOverride \
         noFallthroughCasesInSwitch noPropertyAccessFromIndexSignature noImplicitReturns \
         verbatimModuleSyntax isolatedModules erasableSyntaxOnly skipLibCheck; do
  state="$(flag_state "$f")"
  printf '%-32s %s\n' "$f" "$state"
  case "$f" in
    strict|noUncheckedIndexedAccess|noImplicitOverride|noFallthroughCasesInSwitch|verbatimModuleSyntax|erasableSyntaxOnly)
      [ "$state" = "off" ] && OFF+=("$f") ;;
  esac
done
[ ${#OFF[@]} -gt 0 ] && echo "off (worth a conversation): ${OFF[*]}"

# ---------------------------------------------------------------- linter
echo
echo "== linter ====================================================="
FOUND_LINTER="none"
if [ -f biome.json ] || [ -f biome.jsonc ]; then
  FOUND_LINTER="biome"
elif [ -f .oxlintrc.json ] || [ -f oxlint.json ]; then
  FOUND_LINTER="oxlint"
elif ls .eslintrc* eslint.config.* >/dev/null 2>&1; then
  FOUND_LINTER="eslint"
fi
printf '%-22s %s\n' "config found" "$FOUND_LINTER"
if [ -f package.json ]; then
  for dep in @biomejs/biome oxlint eslint typescript-eslint @typescript-eslint/parser vitest; do
    if grep -q "\"$dep\"" package.json; then
      printf '%-22s %s\n' "$dep" "$(json_value "$dep")"
    fi
  done
fi

# ---------------------------------------------------------------- banned constructs
echo
echo "== banned constructs =========================================="
printf '%-22s %s\n' "any" "$(count_in '\bany\b')"
printf '%-22s %s\n' "as casts" "$(count_in '\bas [A-Za-z_$({]')"
printf '%-22s %s\n' "non-null !" "$(count_in '[]A-Za-z0-9_)]!([.[(,;]| )')"
printf '%-22s %s\n' "@ts-ignore" "$(count_in '@ts-ignore')"
printf '%-22s %s\n' "@ts-expect-error" "$(count_in '@ts-expect-error')"
printf '%-22s %s\n' "enum" "$(count_in '^[[:space:]]*(export )?(const )?enum ')"
printf '%-22s %s\n' "namespace" "$(count_in '^[[:space:]]*(export )?namespace ')"
printf '%-22s %s\n' "parameter props" "$(count_in 'constructor\((public|private|protected|readonly) ')"
echo
echo "read-only: this script writes nothing (audit.sh)"

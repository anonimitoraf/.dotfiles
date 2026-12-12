#!/usr/bin/env bash
# audit.sh — read-only summary of a Node.js project. Writes nothing, installs nothing.
#
#   scripts/audit.sh [dir]        (default: .)

set -uo pipefail

DIR="${1:-.}"
[ -d "$DIR" ] || { echo "audit: no such directory: $DIR" >&2; exit 2; }
cd "$DIR" || exit 2

SRC=()
while IFS= read -r f; do SRC+=("$f"); done < <(
  find . \( -name node_modules -o -name .git -o -name dist -o -name build -o -name out \
            -o -name coverage -o -name .next -o -name .turbo -o -name .wrangler -o -name vendor \) -prune -o \
       -type f \( -name '*.js' -o -name '*.mjs' -o -name '*.cjs' -o -name '*.ts' -o -name '*.mts' -o -name '*.cts' \) -print 2>/dev/null
)

count_in() {
  local n=0 f c
  for f in "${SRC[@]:-}"; do
    [ -n "$f" ] || continue
    c="$(grep -E -c -- "$1" "$f" 2>/dev/null)"; c="${c:-0}"
    case "$c" in ''|*[!0-9]*) c=0 ;; esac
    n=$((n + c))
  done
  printf '%s' "$n"
}

json_value() {
  grep -E -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" package.json 2>/dev/null | head -1 |
    sed -E 's/.*:[[:space:]]*"([^"]*)"/\1/'
}

echo "== runtime ===================================================="
printf '%-24s %s\n' "node (current)" "$(node -v 2>/dev/null || echo 'not found')"
printf '%-24s %s\n' "node lts" "$(node -p "process.release.lts" 2>/dev/null || echo '-')"
if [ -f .nvmrc ]; then printf '%-24s %s\n' ".nvmrc" "$(tr -d '\n' < .nvmrc)"; fi
if [ -f .node-version ]; then printf '%-24s %s\n' ".node-version" "$(tr -d '\n' < .node-version)"; fi
if [ -f package.json ]; then
  printf '%-24s %s\n' "engines.node" "$(node -p "(require('./package.json').engines||{}).node||'-'" 2>/dev/null)"
  printf '%-24s %s\n' "packageManager" "$(node -p "require('./package.json').packageManager||'-'" 2>/dev/null)"
fi
printf '%-24s %s\n' "source files" "${#SRC[@]}"

echo
echo "== modules ===================================================="
if [ -f package.json ]; then
  printf '%-24s %s\n' "type" "$(node -p "require('./package.json').type||'commonjs (default)'" 2>/dev/null)"
  printf '%-24s %s\n' "exports map" "$(node -p "require('./package.json').exports?'yes':'no'" 2>/dev/null)"
  printf '%-24s %s\n' "bin" "$(node -p "require('./package.json').bin?'yes':'no'" 2>/dev/null)"
fi
printf '%-24s %s\n' ".mjs / .cjs / .mts" "$(count_in '\.(mjs|cjs|mts|cts)$' )"
printf '%-24s %s\n' "require() calls" "$(count_in '\brequire\(')"
printf '%-24s %s\n' "node: prefixed" "$(count_in "from ['\"]node:")"
printf '%-24s %s\n' "bare builtin imports" "$(count_in "from ['\"](fs|path|http|url|util|crypto|os|child_process)['\"]")"

echo
echo "== package manager ============================================"
for lock in package-lock.json pnpm-lock.yaml yarn.lock bun.lockb; do
  [ -f "$lock" ] && printf '%-24s %s\n' "$lock" present
done
[ -d node_modules ] && printf '%-24s %s\n' "node_modules" present

echo
echo "== banned / deprecated ========================================"
printf '%-24s %s\n' "new Buffer(" "$(count_in 'new Buffer\(')"
printf '%-24s %s\n' "fs.exists(" "$(count_in '\bfs\.exists\(')"
printf '%-24s %s\n' "url.parse(" "$(count_in 'url\.parse\(')"
printf '%-24s %s\n' "node:domain" "$(count_in "node:domain|require\('domain'\)")"
printf '%-24s %s\n' "createCipher(" "$(count_in 'createCipher\(')"
printf '%-24s %s\n' "process.binding" "$(count_in 'process\.binding\(')"
printf '%-24s %s\n' "exec( with template" "$(count_in 'exec(Sync)?\([^)]*`')"
printf '%-24s %s\n' "execSync(" "$(count_in 'execSync\(')"
printf '%-24s %s\n' "*Sync on fs" "$(count_in '\b(fs\.)?(readFile|writeFile|stat|readdir|unlink|mkdir)Sync\(')"
printf '%-24s %s\n' "process.exit(" "$(count_in 'process\.exit\(')"
printf '%-24s %s\n' "console.log" "$(count_in 'console\.log\(')"
printf '%-24s %s\n' "empty catch" "$(count_in 'catch\s*(\([^)]*\))?\s*\{\s*\}' )"

echo
echo "== config & signals =========================================="
printf '%-24s %s\n' "process.env reads" "$(count_in 'process\.env\.')"
printf '%-24s %s\n' "SIGTERM handler" "$(count_in "on\(\s*['\"]SIGTERM")"
printf '%-24s %s\n' "unhandledRejection" "$(count_in 'unhandledRejection')"
printf '%-24s %s\n' "--env-file in scripts" "$(grep -c 'env-file' package.json 2>/dev/null || true)"
printf '%-24s %s\n' "--experimental-* in scripts" "$(grep -c 'experimental-' package.json 2>/dev/null || true)"

echo
echo "== tooling ===================================================="
[ -f tsconfig.json ] && printf '%-24s %s\n' "tsconfig.json" present
for f in biome.json biome.jsonc eslint.config.js eslint.config.mjs .eslintrc.json .oxlintrc.json vitest.config.ts jest.config.js; do
  [ -f "$f" ] && printf '%-24s %s\n' "$f" present
done
if [ -f package.json ]; then
  node -e '
    const p=require("./package.json");
    const d={...p.dependencies,...p.devDependencies};
    for (const k of ["typescript","tsx","ts-node","pino","vitest","node-fetch","dotenv","nodemon","express","fastify","hono","prisma","zod"]) {
      if (d[k]) console.log(k.padEnd(24), d[k]);
    }
  ' 2>/dev/null
fi

echo
echo "== scripts ===================================================="
node -e 'const s=require("./package.json").scripts||{};for(const [k,v] of Object.entries(s))console.log(k.padEnd(14),v)' 2>/dev/null || echo "no package.json"

echo
echo "read-only: this script writes nothing (audit.sh)"

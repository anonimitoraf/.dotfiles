#!/usr/bin/env bash
# audit.sh — read-only summary of a React project. Writes nothing, installs nothing.
#
#   scripts/audit.sh [dir]        (default: .)

set -uo pipefail

DIR="${1:-.}"
[ -d "$DIR" ] || { echo "audit: no such directory: $DIR" >&2; exit 2; }
cd "$DIR" || exit 2

SRC=()
while IFS= read -r f; do SRC+=("$f"); done < <(
  find . \( -name node_modules -o -name .git -o -name dist -o -name build -o -name .next \
            -o -name coverage -o -name out -o -name .turbo \) -prune -o \
       -type f \( -name '*.tsx' -o -name '*.jsx' -o -name '*.ts' -o -name '*.js' \) -print 2>/dev/null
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

pkg() {
  node -e "const p=require('./package.json');const d={...p.dependencies,...p.devDependencies};console.log(d['$1']||'-')" 2>/dev/null || echo '-'
}

echo "== versions ==================================================="
if [ -f package.json ]; then
  printf '%-26s %s\n' "react" "$(pkg react)"
  printf '%-26s %s\n' "react-dom" "$(pkg react-dom)"
  printf '%-26s %s\n' "react-router / next" "$(pkg react-router)/$(pkg next)"
  printf '%-26s %s\n' "@types/react" "$(pkg @types/react)"
  printf '%-26s %s\n' "eslint-plugin-react-hooks" "$(pkg eslint-plugin-react-hooks)"
  printf '%-26s %s\n' "babel-plugin-react-compiler" "$(pkg babel-plugin-react-compiler)"
  printf '%-26s %s\n' "@testing-library/react" "$(pkg @testing-library/react)"
  printf '%-26s %s\n' "eslint-plugin-jsx-a11y" "$(pkg eslint-plugin-jsx-a11y)"
else
  echo "no package.json"
fi
printf '%-26s %s\n' "source files" "${#SRC[@]}"

echo
echo "== rendering model ==========================================="
[ -d app ] && printf '%-26s %s\n' "app/ directory" "present (RSC?)"
[ -d pages ] && printf '%-26s %s\n' "pages/ directory" present
for f in next.config.js next.config.mjs next.config.ts vite.config.ts vite.config.js react-router.config.ts; do
  [ -f "$f" ] && printf '%-26s %s\n' "$f" present
done
printf '%-26s %s\n' "use client files" "$(count_in "^[\"']use client")"
printf '%-26s %s\n' "use server files" "$(count_in "^[\"']use server")"
printf '%-26s %s\n' "StrictMode" "$(count_in '<StrictMode>')"

echo
echo "== hooks usage ==============================================="
printf '%-26s %s\n' "useState" "$(count_in '\buseState\(')"
printf '%-26s %s\n' "useEffect" "$(count_in '\buseEffect\(')"
printf '%-26s %s\n' "useLayoutEffect" "$(count_in '\buseLayoutEffect\(')"
printf '%-26s %s\n' "useMemo" "$(count_in '\buseMemo\(')"
printf '%-26s %s\n' "useCallback" "$(count_in '\buseCallback\(')"
printf '%-26s %s\n' "memo(" "$(count_in '\bmemo\(')"
printf '%-26s %s\n' "useRef" "$(count_in '\buseRef\(')"
printf '%-26s %s\n' "useReducer" "$(count_in '\buseReducer\(')"
printf '%-26s %s\n' "createContext" "$(count_in 'createContext\(')"
printf '%-26s %s\n' "custom hooks (use* defs)" "$(count_in '^\s*(export )?function use[A-Z]')"

echo
echo "== anti-patterns ============================================="
printf '%-26s %s\n' "key={index}" "$(count_in 'key=\{(index|i|idx)\}')"
printf '%-26s %s\n' "fetch inside useEffect" "$(count_in '\bfetch\(')"
printf '%-26s %s\n' "forwardRef" "$(count_in '\bforwardRef[<(]')"
printf '%-26s %s\n' "React.FC" "$(count_in '(React\.FC|: FC<)')"
printf '%-26s %s\n' "exhaustive-deps disabled" "$(count_in 'eslint-disable.*exhaustive-deps')"
printf '%-26s %s\n' "act( imported" "$(count_in "import \{[^}]*\bact\b")"
printf '%-26s %s\n' "querySelector in components" "$(count_in 'document\.(querySelector|getElementById)')"
printf '%-26s %s\n' "dangerouslySetInnerHTML" "$(count_in 'dangerouslySetInnerHTML')"
printf '%-26s %s\n' ": any / as any" "$(count_in '(: any\b|as any\b)')"
printf '%-26s %s\n' "data-testid" "$(count_in 'data-testid')"
printf '%-26s %s\n' "fireEvent" "$(count_in '\bfireEvent\(')"
printf '%-26s %s\n' "userEvent" "$(count_in '\buserEvent\.')"
printf '%-26s %s\n' "enzyme" "$(count_in '\benzyme\b')"

echo
echo "== files defined inside components (heuristic) ==============="
node - <<'NODE' 2>/dev/null || true
const fs = require("node:fs");
const path = require("node:path");
const hits = [];
function walk(dir) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (["node_modules", ".git", "dist", ".next", "build", "coverage"].includes(entry.name)) continue;
    const p = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(p);
    else if (/\.(tsx|jsx)$/.test(entry.name)) {
      const src = fs.readFileSync(p, "utf8");
      const lines = src.split("\n");
      let depth = 0;
      const stack = [];
      lines.forEach((line, i) => {
        for (const ch of line) { if (ch === "{") depth += 1; else if (ch === "}") depth -= 1; }
        const m = /^\s{2,}function\s+([A-Z]\w*)\s*[(<]/.exec(line);
        if (m && depth >= 1) hits.push(`${p}:${i + 1} ${m[1]}`);
      });
    }
  }
}
walk(".");
if (hits.length === 0) console.log("none detected");
else hits.slice(0, 10).forEach((h) => console.log(h));
NODE

echo
echo "read-only: this script writes nothing (audit.sh)"

#!/usr/bin/env bash
# Find the test command for whatever repo you are in.
#
#   discover-tests.sh [--repo <path>] [--json]
#
# Prints:
#   runner:      the framework that was detected (or none)
#   test:        the command that runs the whole suite
#   single:      how to run one test file (with {file} / {name} placeholders)
#   evidence:    the existing .pi/pragmatic-loop-engineering/evidence/ harness, if any — reuse it, do not add one
#
# Exit 0 when a suite command exists, 1 when the repo has no test setup (in which case stage 2
# must bootstrap one: the standard runner for the stack, never an invented one).
set -uo pipefail

REPO=$(pwd)
JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --json) JSON=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

cd "$REPO" || exit 2

RUNNER=""
TEST_CMD=""
SINGLE=""
NOTE=""
DEPS=""

has() { [ -f "$1" ]; }
has_exe() { [ -x "$1" ]; }

json_field() {  # $1 = key, $2 = value
  [ "$JSON" -eq 1 ] || return 0
  printf '%s' "$1"
}

# --- node -----------------------------------------------------------------------------------
if has package.json; then
  IFS='|' read -r RUNNER TEST_CMD SINGLE NOTE < <(python3 - <<'PY'
import json, os, sys, re
try:
    pkg = json.load(open("package.json"))
except Exception:
    print("node|npm test||package.json unreadable")
    sys.exit()
scripts = pkg.get("scripts") or {}
deps = {**(pkg.get("dependencies") or {}), **(pkg.get("devDependencies") or {})}

def pick(*keys):
    for k in keys:
        if scripts.get(k):
            return k
    return None

if deps.get("vitest") or scripts.get("test", "").startswith("vitest"):
    runner, single = "vitest", "npx vitest run {file}"
elif deps.get("jest") or "jest" in scripts.get("test", ""):
    runner, single = "jest", "npx jest {file}"
elif deps.get("@playwright/test") or deps.get("playwright"):
    runner, single = "playwright", "npx playwright test {file}"
elif deps.get("mocha"):
    runner, single = "mocha", "npx mocha {file} -g '{name}'"
elif deps.get("ava"):
    runner, single = "ava", "npx ava {file}"
elif has := os.path.exists("bunfig.toml"):
    runner, single = "bun", "bun test {file}"
elif scripts.get("test"):
    runner, single = "node", scripts["test"] + " -- {file}"
else:
    runner, single = "", ""

key = pick("test", "test:unit", "test:ci", "spec")
cmd = f"npm run {key}" if key else (scripts.get("test") or "")
note = ""
if key and scripts.get(key) and "vitest" in scripts[key] and "--run" not in scripts[key]:
    note = "vitest in watch mode; use 'npx vitest run' in a loop"
print("|".join([runner, cmd, single, note]))
PY
)
fi

# --- go -------------------------------------------------------------------------------------
[ -z "$TEST_CMD" ] && has go.mod && { RUNNER=go; TEST_CMD="go test ./..."; SINGLE="go test {file} -run {name}"; }

# --- rust -----------------------------------------------------------------------------------
[ -z "$TEST_CMD" ] && has Cargo.toml && { RUNNER=cargo; TEST_CMD="cargo test"; SINGLE="cargo test {name}"; }

# --- jvm ------------------------------------------------------------------------------------
if [ -z "$TEST_CMD" ]; then
  if has build.gradle || has build.gradle.kts; then
    GRADLE=gradle; has_exe ./gradlew && GRADLE=./gradlew
    RUNNER=gradle; TEST_CMD="$GRADLE test"; SINGLE="$GRADLE test --tests '{name}'"
  elif has pom.xml; then
    RUNNER=maven; TEST_CMD="mvn test"; SINGLE="mvn test -Dtest={name}"
  fi
fi

# --- python ---------------------------------------------------------------------------------
# Only when there is a pytest signal. A bare tests/ directory is not one: several ecosystems
# use it, and guessing python there misroutes whole repos.
if [ -z "$TEST_CMD" ]; then
  if has pytest.ini || has conftest.py \
     || grep -qE '^\[tool\.pytest|pytest' pyproject.toml 2>/dev/null \
     || { has tox.ini && grep -q pytest tox.ini 2>/dev/null; } \
     || ls tests/test_*.py tests/**/test_*.py 2>/dev/null | head -1 | grep -q .; then
    RUNNER=pytest; TEST_CMD="python3 -m pytest"; SINGLE="python3 -m pytest {file} -k '{name}'"
  fi
fi

# --- ruby / php / dotnet --------------------------------------------------------------------
[ -z "$TEST_CMD" ] && has Gemfile && grep -q rspec Gemfile 2>/dev/null && {
  RUNNER=rspec; TEST_CMD="bundle exec rspec"; SINGLE="bundle exec rspec {file}"; }
[ -z "$TEST_CMD" ] && has phpunit.xml && { RUNNER=phpunit; TEST_CMD="vendor/bin/phpunit"; SINGLE="vendor/bin/phpunit --filter {name}"; }
if [ -z "$TEST_CMD" ]; then
  for f in *.sln; do [ -e "$f" ] && { RUNNER=dotnet; TEST_CMD="dotnet test"; SINGLE="dotnet test --filter {name}"; break; }; done
fi

# --- make -----------------------------------------------------------------------------------
if [ -z "$TEST_CMD" ] && has Makefile && grep -qE '^test:' Makefile 2>/dev/null; then
  RUNNER=make; TEST_CMD="make test"; SINGLE="make test"
fi

# --- existing evidence harness ---------------------------------------------------------------
EVIDENCE=""
[ -x .pi/pragmatic-loop-engineering/evidence/run.sh ] && EVIDENCE=".pi/pragmatic-loop-engineering/evidence/run.sh"

if [ "$JSON" -eq 1 ]; then
  python3 - "$RUNNER" "$TEST_CMD" "$SINGLE" "$NOTE" "$EVIDENCE" <<'PY'
import json, sys
runner, test, single, note, evidence = sys.argv[1:6]
print(json.dumps({
    "runner": runner or None,
    "test": test or None,
    "single": single or None,
    "note": note or None,
    "evidenceHarness": evidence or None,
}, indent=2))
PY
else
  printf 'runner:   %s\n' "${RUNNER:-none detected}"
  printf 'test:     %s\n' "${TEST_CMD:-—}"
  printf 'single:   %s\n' "${SINGLE:-—}"
  [ -n "$NOTE" ] && printf 'note:     %s\n' "$NOTE"
  if [ -n "$EVIDENCE" ]; then
    printf 'evidence: %s  (exists — reuse and extend it, never write a second harness)\n' "$EVIDENCE"
  else
    printf 'evidence: none (stage 1 copies templates/evidence/ into .pi/pragmatic-loop-engineering/evidence/)\n'
  fi
  if [ -z "$TEST_CMD" ]; then
    printf '\nno test command found — stage 2 must bootstrap the standard runner for this stack.\n'
  fi
fi

[ -n "$TEST_CMD" ] && exit 0 || exit 1

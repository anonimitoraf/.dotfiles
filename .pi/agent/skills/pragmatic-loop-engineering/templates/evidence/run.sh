#!/usr/bin/env bash
# Copy into a repo as .pi/pragmatic-loop-engineering/evidence/run.sh and adapt.
#
# Contract (see templates/repo-layout.md):
#   $1 = output directory, already created and empty
#   append exactly one line per DoD row:   <row>\tPASS|FAIL[\t<detail>]
#   write every artifact into $1
#   exit code is ignored — status.tsv is the verdict, so one red row does not hide the rest
#
# Nothing here may write to the database or to the app. Capture measures; it does not change.
set -uo pipefail

out=${1:?usage: run.sh <output-dir>}
status="$out/status.tsv"
: > "$status"

export PL_OUT_DIR="$out"
export PL_BASE_URL="${PL_BASE_URL:-http://127.0.0.1:3000}"

# shellcheck disable=SC2317
row() {
  local id=$1 verdict=$2 detail=${3:-}
  printf '%s\t%s' "$id" "$verdict" >> "$status"
  [ -n "$detail" ] && printf '\t%s' "$detail" >> "$status"
  printf '\n' >> "$status"
}

# --- playwright rows -----------------------------------------------------------------------
# Each spec writes its own artifacts and its own status line, so several can run in one pass.
if [ -d "$(dirname "$0")/specs" ]; then
  npx --no-install playwright test \
    --config "$(dirname "$0")/playwright.config.ts" \
    --output "$out/pw" 2> "$out/playwright.stderr.txt" || true
fi

# --- api rows ------------------------------------------------------------------------------
# bash "$(dirname "$0")/example.api.sh" D2 "$PL_BASE_URL/api/health" 200

# --- database rows -------------------------------------------------------------------------
# bash "$(dirname "$0")/example.sql.sh" D3 "select count(*) from users where email='x@y'" 1

# Any row with no line is reported as missing by capture-evidence.sh. Do not invent a PASS.

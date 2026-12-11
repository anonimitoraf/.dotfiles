#!/usr/bin/env bash
# Stage 2 proof: the test harness can actually go red.
#
#   selftest-harness.sh [--repo <path>] [--command "<cmd that must fail>"] [--keep]
#
# Looks at a repo with a test runner. It injects one deliberately failing test, runs *only that
# test*, and requires:
#
#   1. a non-zero exit, and
#   2. the injected test's name to appear in the output
#
# Then removes the file. Result goes to .pi/pragmatic-loop-engineering/proof/harness.txt.
#
# Why: whoever bootstraps a harness also chooses what counts as proof. A runner that cannot
# report red proves nothing, and a brand-new suite where everything passes first try is evidence
# of nothing. This is the cheapest possible check that the suite is a measuring device.
set -uo pipefail

REPO=$(pwd)
CMD=""
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --command) CMD=$2; shift 2 ;;
    --keep) KEEP=1; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

HERE=$(cd "$(dirname "$0")" && pwd)
cd "$REPO" || exit 2

LOOP="$REPO/.pi/pragmatic-loop-engineering"
mkdir -p "$LOOP/proof"
PROOF="$LOOP/proof/harness.txt"

RUNNER=$("$HERE/discover-tests.sh" --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("runner") or "")' 2>/dev/null)
NAME="pl_selftest_$$"
INJECTED=""      # file we created, removed on exit
RUN_CMD=""       # command that runs only the injected test
FAIL_HINT="$NAME"

cleanup() {
  [ -n "$INJECTED" ] && [ "$KEEP" -eq 0 ] && rm -f "$INJECTED"
  [ "$KEEP" -eq 0 ] && rm -rf __pycache__ .pytest_cache 2>/dev/null
  return 0
}
trap cleanup EXIT

case "${RUNNER:-none}" in
  vitest|jest|mocha|playwright|ava|node|bun)
    case "$RUNNER" in
      playwright) INJECTED="$NAME.spec.ts"; BODY='import { test, expect } from "@playwright/test";
test("'"$NAME"'", async () => { expect(1).toBe(2); });' ;;
      mocha) INJECTED="$NAME.test.js"; BODY='describe("'"$NAME"'", () => { it("fails on purpose", () => { throw new Error("'"$NAME"'"); }); });' ;;
      node) INJECTED="$NAME.test.mjs"; BODY='import test from "node:test";
import assert from "node:assert";
test("'"$NAME"'", () => { assert.strictEqual(1, 2); });' ;;
      bun) INJECTED="$NAME.test.ts"; BODY='import { test, expect } from "bun:test";
test("'"$NAME"'", () => { expect(1).toBe(2); });' ;;
      *) INJECTED="$NAME.test.ts"; BODY='import { test, expect } from "vitest";
test("'"$NAME"'", () => { expect(1).toBe(2); });' ;;
    esac
    printf '%s\n' "$BODY" > "$INJECTED"
    RUN_CMD=$(case "$RUNNER" in
      vitest) echo "npx vitest run $INJECTED" ;;
      jest) echo "npx jest $INJECTED" ;;
      mocha) echo "npx mocha $INJECTED" ;;
      playwright) echo "npx playwright test $INJECTED" ;;
      ava) echo "npx ava $INJECTED" ;;
      bun) echo "bun test $INJECTED" ;;
      node) echo "node --test $INJECTED" ;;
    esac) ;;
  pytest)
    INJECTED="test_$NAME.py"
    printf 'def test_%s():\n    assert 1 == 2\n' "$NAME" > "$INJECTED"
    RUN_CMD="python3 -m pytest $INJECTED -q" ;;
  go)
    INJECTED="pl_selftest_$$_test.go"
    printf 'package main\n\nimport "testing"\n\nfunc Test%s(t *testing.T) { t.Fatalf("fails on purpose") }\n' "$NAME" > "$INJECTED"
    RUN_CMD="go test ./... -run Test$NAME" ;;
  cargo)
    mkdir -p tests; INJECTED="tests/$NAME.rs"
    printf '#[test]\nfn %s() { assert_eq!(1, 2); }\n' "$NAME" > "$INJECTED"
    RUN_CMD="cargo test $NAME" ;;
  *)
    if [ -n "$CMD" ]; then
      RUN_CMD=$CMD
    else
      {
        echo "# harness self-test — not run"
        echo
        echo "runner: ${RUNNER:-none detected}"
        echo
        echo "No injectable test runner found. Bootstrap the standard runner for this stack, then"
        echo "re-run. If the runner cannot be injected automatically, pass an explicit command that"
        echo "is known to fail:"
        echo
        echo "  selftest-harness.sh --command '<command that must exit non-zero>'"
      } > "$PROOF"
      echo "cannot self-test runner '${RUNNER:-none}' automatically — see $PROOF" >&2
      exit 1
    fi ;;
esac

echo "runner:  $RUNNER"
echo "inject:  ${INJECTED:-<none>}"
echo "command: $RUN_CMD"
echo

set +e
OUT=$(eval "$RUN_CMD" 2>&1)
RC=$?
set -e

{
  echo "# harness self-test"
  echo
  echo "runner:  $RUNNER"
  echo "injected: ${INJECTED:-<none>}"
  echo "command: $RUN_CMD"
  echo "exit:    $RC   (a red result is the pass condition)"
  echo
  echo '```'
  printf '%s\n' "$OUT" | tail -40
  echo '```'
} > "$PROOF"

if [ $RC -eq 0 ]; then
  echo "FAIL: the injected failing test passed. This runner cannot report red." >&2
  echo "proven not red — $PROOF" >&2
  exit 1
fi

if ! printf '%s' "$OUT" | grep -qiE "$FAIL_HINT|fails on purpose|expect|assert"; then
  echo "FAIL: non-zero exit, but nothing in the output names the injected test." >&2
  echo "That is a crash, not a red test. See $PROOF" >&2
  exit 1
fi

echo "ok: harness reports the injected failure (exit $RC) — $PROOF"

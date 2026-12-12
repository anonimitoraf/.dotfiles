# testing — node:test, coverage, snapshots

The built-in runner has been **stable since Node 20.0.0** and ships coverage, snapshots, mocking and a
watch mode. [2] If a repo has no test infrastructure, start here: zero dependencies, zero config, and it
runs the same module system as production.

Fit the repo: if it already has Vitest, write Vitest tests — do not add a second runner to the same
package.

## The shape of a test

```js right
import { test } from "node:test";
import assert from "node:assert/strict";

function add(a, b) {
  return a + b;
}

test("add sums two numbers", () => {
  assert.equal(add(2, 3), 5);
});
```

`node --test` finds `*.test.js`, `test/*.js` and friends; `node --test 'src/**/*.test.js'` takes globs.
[2] Run it the same way in CI.

## One assertion per behaviour, named as a behaviour

```js anti
import { test } from "node:test";
import assert from "node:assert/strict";

test("works", () => {
  assert.ok(true); // green forever: it asserts nothing about the code
});
```

A test named "works" that asserts `true` is worse than no test: it reports green forever. The name should
fail in the output: `rejects when the id is missing`, not `should work`.

## Async: await it, do not race it

```js anti
import { test } from "node:test";
import assert from "node:assert/strict";

test("resolves", () => {
  Promise.resolve(1).then((v) => assert.equal(v, 1)); // returns before the assertion runs
  // green forever, and an unhandled rejection if it fails
});
```

```js right
import { test, mock } from "node:test";
import assert from "node:assert/strict";

test("waits for the promise", async () => {
  const value = await Promise.resolve(1);
  assert.equal(value, 1);
});

test("mocks a function", () => {
  const fn = mock.fn((n) => n * 2);
  assert.equal(fn(2), 4);
  assert.equal(fn.mock.callCount(), 1);
});
```

Timers can be mocked too (`mock.timers.enable({ apis: ["setTimeout"] })`), which is the correct answer to
"the test sleeps for 5 seconds". [2]

## Snapshots: for structure, not for behaviour

```js ignore
import { test } from "node:test";
import assert from "node:assert/strict";

test("config shape", (t) => {
  t.assert.snapshot({ version: 1, features: ["a", "b"] });
  assert.ok(true);
});
```

Snapshots are useful for serialisable output you *want* to notice changing. They are a liability when
they replace an assertion about behaviour: a snapshot diff can be accepted blindly, and a passing
snapshot says nothing about correctness. Keep them for config/rendered structures, and always read the
diff.

## Coverage tells you what is untested, not what is tested

```bash
node --test --experimental-test-coverage
```

Read it for the reverse signal — an uncovered error branch is a real gap. Do not adopt a percentage
target: it produces tests that execute lines without asserting anything. [2]

## Structure that pays off

| Rule | Why |
|---|---|
| test through the public boundary | tests that call private functions break on every refactor |
| one temp dir per test via `mkdtemp`, cleaned in `finally` | tests that share `/tmp` fail in parallel |
| no real network, no real clock | `mock.timers`, injected clients, `127.0.0.1` fixtures |
| failure messages carry the input | `assert.equal(got, want, JSON.stringify(input))` |
| a failing test must fail *for the reason in its name* | otherwise you cannot trust green |

## When to use Vitest instead

- The package also tests browser/DOM code (React, jsdom/happy-dom).
- The repo already has Vite and its transform pipeline (TS with enums/decorators, `paths`).
- You need watch-mode HMR-style reruns and inline snapshots with rich diffs.

Otherwise `node:test` is fewer moving parts, and it is the same runtime that will run the code.

## Escape clause

- Coverage of generated code, migrations and type-only files is noise: exclude them.
- A test may use sync I/O and `execSync`; tests own their process.
- Snapshot-heavy tests are legitimate for a CLI's `--help` output or a formatter.

## Version note

`node:test`: added 18.0/16.17, **stable 20.0.0**. Snapshot testing and `mock.timers`: later 20.x–22.x
lines. `--test-rerun-failures`: recent 26.x. Coverage flag is still marked experimental in places —
check `node --help`. [1][2]

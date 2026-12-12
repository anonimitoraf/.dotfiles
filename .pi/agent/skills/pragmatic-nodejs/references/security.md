# security — the paths an attacker actually takes

Node's own threat list is the shortest useful checklist: DoS of the HTTP server (CWE-400), DNS
rebinding (CWE-346), sensitive information exposure (CWE-552), request smuggling (CWE-444), timing
attacks (CWE-208), malicious third-party modules (CWE-1357), memory access violations (CWE-284),
monkey patching (CWE-349), prototype pollution (CWE-1321), uncontrolled search path (CWE-427) — plus
the permission model and "experimental features in production". [3]

This file covers the ones a code review can catch.

## Never build a shell command from input

```js anti
import { exec } from "node:child_process";

export function convert(userPath) {
  return new Promise((resolve, reject) => {
    exec(`ls ${userPath}`, (err, stdout) => (err ? reject(err) : resolve(stdout)));
  });
}
console.log(await convert("/tmp; echo pwned"));
```

`exec` runs a shell, so `;`, `$(…)`, backticks and spaces are all active. The command above prints
`pwned` — no vulnerability scanner needed.

```js right
import { execFile } from "node:child_process";
import { promisify } from "node:util";

const run = promisify(execFile);

export async function list(userPath) {
  const { stdout } = await run("ls", ["--", userPath]); // argv array, no shell
  return stdout;
}
console.log(typeof list);
```

`execFile`/`spawn` with an array never invokes a shell. Add `--` to stop option parsing, and validate the
argument anyway: a path like `../../etc` is still a problem.

## Paths: resolve, then confine

```js right
import path from "node:path";

const ROOT = "/srv/uploads";

export function resolveInsideRoot(requested) {
  const resolved = path.resolve(ROOT, requested);
  const rel = path.relative(ROOT, resolved);
  if (rel.startsWith("..") || path.isAbsolute(rel)) throw new Error("path escapes root");
  return resolved;
}

try {
  resolveInsideRoot("../../etc/passwd");
} catch (err) {
  console.log("blocked:", err.message);
}
```

`path.resolve` alone is not enough — it happily produces a path outside the root. `path.relative` +
`startsWith("..")` is the check. On Windows also reject drive-absolute and UNC forms; `isAbsolute` on
the relative result covers the common cases.

## Prototype pollution

```js anti
export function merge(target, source) {
  for (const key of Object.keys(source)) target[key] = source[key];
  return target;
}
console.log(JSON.stringify(merge({}, JSON.parse('{"__proto__":{"polluted":true}}'))));
console.log({}.polluted); // true — every object in the process is now tainted
```

```js right
export function merge(target, source) {
  for (const [key, value] of Object.entries(source)) {
    if (key === "__proto__" || key === "constructor" || key === "prototype") continue;
    Object.defineProperty(target, key, { value, enumerable: true, writable: true, configurable: true });
  }
  return target;
}
const merged = merge({}, JSON.parse('{"__proto__":{"polluted":true}}'));
console.log(merged.polluted === undefined, {}.polluted === undefined);
```

Anything that merges user-controlled JSON into an object needs this: `Object.assign`, spread on
`__proto__`, lodash `merge`, recursive defaults. `Object.create(null)` for dictionaries is the other
half of the defence.

## Timing: compare secrets in constant time

```js right
import { timingSafeEqual } from "node:crypto";

export function safeEqual(a, b) {
  const left = Buffer.from(String(a));
  const right = Buffer.from(String(b));
  if (left.length !== right.length) return false; // length leaks, content does not
  return timingSafeEqual(left, right);
}

console.log(safeEqual("token", "token"), safeEqual("token", "other"));
```

`===` on a token is a timing oracle (CWE-208). Same for HMAC verification and password comparison —
though for passwords you want `crypto.scrypt`/`argon2` and their built-in verify, not a manual compare.

## Supply chain

| Rule | Command / setting |
|---|---|
| commit the lockfile, install from it | `npm ci`, never `npm install`, in CI |
| disable lifecycle scripts by default | `npm ci --ignore-scripts`, then allow the few you trust |
| pin the runtime | `engines` + `.nvmrc`, and `packageManager` for the PM |
| audit before adding a dependency | `npm audit signatures`, `npm view <pkg> repository`, prefer fewer deps |
| verify provenance where published | `npm audit signatures` / `npm publish --provenance` [3] |
| no install-time surprises in a PR | a new dependency in a diff is a security review, not a formatting change |

The permission model (stable since 23.5/22.13) confines a process at runtime: `--permission` denies fs,
child processes, workers and addons by default; then `--allow-fs-read`, `--allow-fs-write`,
`--allow-child-process`, `--allow-worker` open exactly what is needed. `--permission-audit` reports what
was used. [2][3]

```bash
node --permission --allow-fs-read=./data ./server.js
```

Use it for untrusted plugins, code runners, and anything processing user-supplied files. Not for a
normal server that legitimately touches the filesystem.

## HTTP hardening

| Threat | Minimum mitigation |
|---|---|
| DoS (CWE-400) | `server.requestTimeout`, `server.headersTimeout`, body size caps, per-IP limits |
| Request smuggling (CWE-444) | keep `http` up to date; never proxy with mismatched header handling; do not hand-parse `Content-Length` |
| DNS rebinding (CWE-346) | validate the `Host` header against an allowlist |
| Info exposure (CWE-552) | no `err.stack`/`err.message` to clients; static roots must be resolved and confined |
| Header injection | never pass user input into `res.setHeader` unvalidated |

## Secrets

Read from env or a secret store at startup; never from a file in the repo, never logged, never sent to a
third party in error reports. Rotate on leak — a token in a git history is a leaked token, even after
the force-push.

## Escape clause

- Tools that intentionally run user code (a build service, a sandbox runner) need `--permission` and a
  container, not string sanitising.
- Internal CLIs on a trusted machine may `exec` freely; say so in the README rather than weakening the
  rule everywhere.

## Version note

`--permission`: added 20.0.0, no longer experimental 22.13.0/23.5.0. `--permission-audit`: recent
26.x. `timingSafeEqual`: Node 6.6. `--experimental-*` in production is called out explicitly as a
security concern in Node's own guidance. [1][2][3]

---
name: pragmatic-nodejs
description: Load BEFORE writing, editing, reviewing or debugging any Node.js code — server code, HTTP handlers, CLIs, scripts, workers, build tooling, package.json, npm scripts, or anything importing node:*. Also load before answering questions about Node versions/LTS, ESM vs CommonJS, running TypeScript on Node, process.env, streams, error handling, child_process, or Node security. Covers the runtime that actually executes the code, not just its types.
---

# pragmatic-nodejs

The runtime is the contract. Types are erased, `node_modules` is world-writable, and the process either
exits cleanly or leaves a half-written file behind. Rules here are about what the process does, not
what the type checker believed.

Read a file from `references/` when the table in *Categories* sends you there. Do not read all ten.

## Retrieve, do not recall

Node ships a major every six months, flips defaults in minors, and removes experimental flags without
fanfare. Run a command before asserting anything about versions or flags:

```bash
node -v && node -p "process.release.lts"     # which line, and is it an LTS?
npm view node engines                         # what did the ecosystem pin?
node --help | grep -E "strip-types|env-file|permission|watch"
```

Verified for this skill (Dec 2026): **26.x = LTS "Lithium"**, 24.x "Krypton" and 22.x "Jod" in
maintenance, 20.x EOL'd March 2026, 27.x in alpha. [1]

## Sources

| # | Source | Used for |
|---|---|---|
| 1 | Node.js release index — https://nodejs.org/dist/index.json · release schedule — https://github.com/nodejs/Release | version lines, LTS names, EOL dates |
| 2 | Node.js API docs — https://nodejs.org/api/ (typescript, test, permissions, cli, esm, sqlite, process) | what is stable, what is experimental, exact flag names |
| 3 | Node.js security best practices — https://nodejs.org/en/learn/getting-started/security-best-practices | the threat list (CWE-400, CWE-346, CWE-552, CWE-444, CWE-208, CWE-1357, CWE-349, CWE-1321, CWE-427) |
| 4 | Node.js deprecations — https://nodejs.org/api/deprecations.html | `DEPxxxx` codes and their replacements |
| 5 | `pragmatic-typescript` skill (this repo) | the type layer: tsconfig, erasable syntax, `any`/`as` bans |
| 6 | Node.js modules/packages docs — https://nodejs.org/api/packages.html | `exports`, conditional exports, dual publish |

## Step 0 — detect, never ask

| Fact | Where | Why it changes the answer |
|---|---|---|
| Node major + LTS line | `node -v`, `engines`, `.nvmrc` | type stripping, permission model and test-runner features are version-gated |
| module system | `package.json` `"type"`, file extensions | ESM vs CJS decides import form, `__dirname`, and whether `require(esm)` matters |
| TypeScript at runtime? | `tsx`/`ts-node`/`--strip-types`/build step | ets the whole "which syntax is legal" question (`typescript.md`) |
| process manager | systemd, Docker `CMD`, serverless, `pm2` | decides signal handling and graceful shutdown (`process-config.md`) |
| package manager | lockfile present, `packageManager` field | decides `npm ci` vs `npm install`, and workspace commands |
| existing linter/test runner | configs, devDependencies | fit in; do not introduce a second one |

## Hard bans — refuse, do not improvise

| Ban | Instead | Why |
|---|---|---|
| `new Buffer(n)` (DEP0005) | `Buffer.alloc(n)` / `Buffer.from(x)` | uninitialised memory |
| `fs.exists()` (DEP0034) | `fs.access()` / `stat()` | race between check and use |
| `url.parse()` (DEP0167) | `new URL()` | legacy parser is not spec-compliant |
| `node:domain` | `AbortController` + explicit error propagation | deprecated, leaks |
| `process.binding()` / `require('internal/...')` | public API, or file a bug | not a supported surface |
| `crypto.createCipher` / `createDecipher` | `createCipheriv` / `createDecipheriv` | no IV, derives keys unsafely |
| `exec("cmd " + userInput)` | `execFile`/`spawn` with an argv array | shell injection |
| sync `fs.*Sync` inside a request handler | `fs/promises` | blocks the event loop for every request |
| `process.exit()` mid-request | let the request finish, then exit | truncates in-flight responses |
| `console.log` as the logging strategy | a structured logger (`pino`) | no levels, no context, no redaction |
| `try { … } catch { /* ignore */ }` | handle, or rethrow with `cause` | silent data loss |
| `JSON.parse` on untrusted input without validation | parse into `unknown`, then validate | prototype pollution (CWE-1321) |
| `node --experimental-*` in production | stable API, or pin and document | experimental features change without notice [3] |
| `import './x'` without an extension in ESM | `./x.js` — real extension | Node does not guess extensions in ESM |

## TypeScript on Node — the one fact people miss

Node runs TypeScript by **erasing** types, and that has been **stable since 24.12.0 / 25.2.0**; it is on
by default since 22.18.0 and 23.6.0. [2] So:

- Enums, namespaces with runtime code, parameter properties and `import x = require()` throw
  `ERR_UNSUPPORTED_TYPESCRIPT_SYNTAX` — they need a transform, and `--experimental-transform-types`
  was **removed in Node 26**. [2]
- `tsconfig.json` is ignored: no `paths`, no downleveling, no `jsx`. `.tsx` is not supported. [2]
- Import specifiers must carry the real extension (`./user.ts`), and type-only imports need the
  `type` keyword. [2]

So: `erasableSyntaxOnly: true`, `verbatimModuleSyntax: true`, `module: nodenext`,
`allowImportingTsExtensions: true` in any project that lets Node run its source. Detail and tsconfig:
`references/typescript.md`; the type-level rules live in the `pragmatic-typescript` skill.

## Categories — read one when the situation matches

| Pri | File | Read it when |
|---|---|---|
| 1 | `references/typescript.md` | running `.ts` on Node, or a syntax error the runtime blames on types |
| 2 | `references/modules.md` | ESM/CJS, `exports`, `import.meta`, dual publishing |
| 3 | `references/process-config.md` | env vars, config, exit codes, signals, graceful shutdown |
| 4 | `references/async-io.md` | streams, `fs/promises`, timeouts, `AbortController`, concurrency |
| 5 | `references/errors-logging.md` | error propagation, `cause`, logging, request-level error handling |
| 6 | `references/security.md` | user input, `child_process`, file paths, secrets, supply chain, hardening |
| 7 | `references/testing.md` | `node:test`, coverage, snapshots, watch mode |
| 8 | `references/performance.md` | profiling, workers, event-loop blocking, caches |
| 9 | `references/cli-and-scripts.md` | writing a CLI, `node:util` `parseArgs`, stdout/stderr, exit codes |
| 10 | `references/environment.md` | Step 0 in full: version → feature matrix, LTS policy, engines |

## Where the ecosystem disagrees — say so

| Topic | Disagreement | Rule here |
|---|---|---|
| `node:test` vs Vitest | built-in runner is stable and dependency-free [2]; most front-end repos already have Vitest | fit the repo. New repo with no browser code → `node:test`; anything sharing tests with React/DOM → Vitest |
| ESM everywhere vs CJS still | ESM is the default for new code, but CJS is far from dead and `require(esm)` now works for sync modules [2] | match the repo's `"type"`. New library → ESM-first with an `exports` map, CJS only if a consumer needs it |
| `tsx`/`ts-node` vs native strip-types | native is stable and zero-dependency [2]; type-stripping cannot do enums or `paths` | new code with erasable-only syntax → native. Anything needing transforms/`paths` → `tsx`, and say why |
| middlewares vs raw `node:http` | frameworks solve routing, body limits, and timeouts | do not hand-roll a router for production; use the framework the repo already has |
| `pino` vs `console` | `console` is fine for CLIs | any long-running process → structured logs with levels |

## LLM failure modes — the ones a reviewer deletes on sight

1. `fs.readFileSync` inside a request handler "because it is simpler".
2. `exec` with a template string and user input.
3. `process.exit(1)` inside an async handler, truncating the response.
4. `catch (e) {}` or `catch (e) { console.log(e) }` with no rethrow and no status code.
5. `JSON.parse` on a request body with no schema, then reading `body.user.isAdmin`.
6. `setTimeout(resolve, ms)` as a sleep in tests, and `await new Promise(r => setTimeout(r, 0))` in code.
7. `__dirname` in an ESM file (use `import.meta.dirname`).
8. A `try/catch` that converts every error into a 500 with no log line and no `cause`.
9. `npm install` in CI instead of `npm ci`, and a lockfile that is not committed.
10. Adding `--experimental-*` to a production `CMD`.

## Review checklist

```
[ ] node -v matches engines/.nvmrc; no EOL line in production
[ ] module system consistent; every ESM specifier has a real extension
[ ] no deprecated API (Buffer(), fs.exists, url.parse, domain, createCipher)
[ ] all env/config validated once at startup, not read inline at use sites
[ ] SIGTERM/SIGINT handled: stop accepting, drain, then exit 0
[ ] no sync fs or CPU-heavy work on the request path
[ ] every await has a timeout or an AbortSignal somewhere above it
[ ] errors carry `cause`, get logged with context, and map to a status code
[ ] user input never reaches a shell; paths are resolved and confined
[ ] lockfile committed; `npm ci` in CI; no experimental flags in production
```

`references/_sections.md` indexes the rules; `_template.md` is the shape a new rule takes.
`scripts/check-snippets.mjs` runs every example in `references/` on the local Node to prove the book is
not lying. `scripts/audit.sh <dir>` prints a read-only project summary.

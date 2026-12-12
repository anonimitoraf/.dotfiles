# Rule index

Read `SKILL.md` first. This file is the map: which reference answers which question, in what order,
and where the ecosystem disagrees.

## Priority

| Pri | File | Impact | Question it answers |
|---|---|---|---|
| 1 | `typescript.md` | CRITICAL | Which TypeScript syntax can Node actually run? |
| 2 | `modules.md` | CRITICAL | ESM or CJS here, and what does the specifier look like? |
| 3 | `process-config.md` | CRITICAL | How does this process start, read config, and stop? |
| 4 | `async-io.md` | HIGH | Streams, filesystem, timeouts, cancellation, concurrency |
| 5 | `errors-logging.md` | HIGH | Where does the error go, and what does the operator see? |
| 6 | `security.md` | HIGH | Input, shells, paths, secrets, supply chain |
| 7 | `testing.md` | MEDIUM | `node:test`, coverage, snapshots |
| 8 | `performance.md` | MEDIUM | Event loop, workers, profiling, caches |
| 9 | `cli-and-scripts.md` | MEDIUM | Argument parsing, exit codes, stdout vs stderr |
| 10 | `environment.md` | MEDIUM | Which Node line is this, and which features does it have? |

## Where the ecosystem disagrees

| Topic | Disagreement |
|---|---|
| `node:test` vs Vitest | built-in runner is stable [2]; front-end-adjacent repos already have Vitest |
| ESM vs CJS for a new library | ESM-first is the modern default; `require(esm)` softens the CJS consumer story for sync modules [2] |
| native type stripping vs `tsx` | native is stable and dependency-free but cannot transform [2]; `tsx` handles enums and `paths` |
| `console` vs a structured logger | `console` is legitimate for CLIs, a liability for services |
| `--watch` vs nodemon | native watch mode is stable [2]; nodemon still wins for complex restart logic |

## Code fences are executable

Every reference tags its examples so `scripts/check-snippets.mjs` can run them on the local Node:

| Fence | Meaning |
|---|---|
| ```` ```js right ```` | must run and exit 0 |
| ```` ```js wrong ```` | must fail (non-zero exit / thrown error) |
| ```` ```js anti ```` | the banned pattern — must **run fine**, because nothing stops you |
| ```` ```ts right ```` | must run under type stripping (Node ≥ 22.18) |
| ```` ```ts wrong ```` | must fail under type stripping |
| ```` ```js ignore ```` | not executed (fragments, config, pseudo-code) |

Optional gates on the Node major: ```` ```js right min=22 ````, ```` ```js wrong max=24 ````.
A `right` example that fails is a bug in this skill; an `anti` example that fails means the ban is
ordinary runtime enforcement, and the rule should be rewritten.

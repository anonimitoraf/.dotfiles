# pragmatic-nodejs

A skill for code that has to survive a real process: request paths that must not block, shutdowns that
must not truncate, errors that must not vanish.

## Why it exists

Node changes faster than a model's memory of it, and the changes are the kind that break code at
runtime rather than at review time:

- Type stripping became **stable** (24.12 / 25.2) and `--experimental-transform-types` was **removed in
  Node 26** — so `enum`, runtime namespaces and parameter properties are no longer runnable on Node at
  all. [2]
- The permission model is stable since 22.13/23.5; `node:test` has been stable since 20.0.0. [2]
- 20.x is EOL as of March 2026; 26.x is the active LTS. [1]

None of that is guessable. So the skill ships the **version facts as commands** (`node -v`,
`node -p "process.release.lts"`, `node --help | grep strip-types`) and gives every rule a source.

## Layout

```
SKILL.md               router: retrieval, sources, Step 0, bans, the TypeScript-on-Node contract, checklist
references/
  _sections.md         rule index, ecosystem disagreements, fence conventions
  _template.md         the shape a new rule takes
  typescript.md        what Node can actually run: erasure, the four fatal constructs, tsconfig
  modules.md           ESM/CJS, node: prefix, import.meta, exports maps, dual publish
  process-config.md    env validation, --env-file, exit codes, SIGTERM, drain
  async-io.md          timeouts, AbortSignal, atomic writes, streams, bounded concurrency
  errors-logging.md    cause chains, AggregateError, structured logs, request error mapping
  security.md          shells, path confinement, prototype pollution, timing, supply chain, hardening
  testing.md           node:test, mocking, snapshots, when to use Vitest
  performance.md       profiling, workers, bounded caches, event-loop delay
  cli-and-scripts.md   parseArgs, stdout vs stderr, exit codes, package scripts
  environment.md       version/LTS table, feature availability, container notes
scripts/
  check-snippets.mjs   runs every example on the local Node
  audit.sh             read-only project summary
```

## The snippet harness

Examples are executable claims, not illustrations:

| Fence | Requirement |
|---|---|
| ```` ```js right ```` | exits 0 |
| ```` ```js wrong ```` | exits non-zero |
| ```` ```js anti ```` | exits 0 — the banned pattern runs fine, which is the point |
| ```` ```ts right ```` | exits 0 under native type stripping |
| ```` ```ts wrong ```` | exits non-zero (`ERR_UNSUPPORTED_TYPESCRIPT_SYNTAX`, `ReferenceError`, …) |
| ```` ```js ignore ```` | not executed |

Version gates on the running Node major: ```` ```js right min=22 ````. Snippets run in `$TMPDIR` with
`stdin` closed, a 15s timeout, and no network access; nothing is written outside the temp directory.

```bash
node scripts/check-snippets.mjs                 # all references
node scripts/check-snippets.mjs --file modules.md
node scripts/check-snippets.mjs --verbose       # prints the temp path of a failing snippet
```

`anti` fences are the interesting ones: they prove the runtime will not save you. If one starts failing,
the pattern has become an error and the ban can be rewritten as `wrong`.

## Auditing a project

```bash
scripts/audit.sh path/to/repo
```

Prints runtime + engines, module system, package manager, counts of deprecated and banned APIs
(`new Buffer(`, `url.parse`, `exec` with a template string, `*Sync` calls, `process.exit`, empty
catches), config/signal handling, tooling, and the npm scripts. Read-only — verified by checksum.

## Adding a rule

1. Copy `references/_template.md` into the right aspect file.
2. Rule, why, one `wrong` or `anti`, one `right`, escape clause, version note, sources.
3. Tag the fences and run `node scripts/check-snippets.mjs --file <file>.md`.
4. Add the rule to `_sections.md`, and to the bans table in `SKILL.md` if it is a refusal.

## Keeping it honest

```bash
node -v && node -p "process.release.lts"
node --help | grep -E "strip-types|env-file|permission"
```

When a new major lands, re-run the harness: a `right` example that stops running is the skill telling
you it has gone stale.

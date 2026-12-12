# environment — detect the repo before advising

The same TypeScript question has different correct answers per project shape and compiler version.
Do this once, in one screen, before writing code or offering advice.

```bash
npx tsc -v                                   # 5.x? 6.x? 7.x? — nothing below is version-free
npx tsc --showConfig | head -40              # resolved config, includes whatever `extends` hid
scripts/audit.sh .                           # this skill's read-only summary: flags, linter, counts
```

Read `package.json` for `type`, `exports`, `types`, `bin`, `workspaces`, `next`, `wrangler`, and the
`typescript`/`eslint`/`@biomejs/biome`/`oxlint` devDependencies. That plus `tsc --showConfig` is the
whole detection step.

## Archetypes

| Archetype | Signals | Type-layer consequences |
|---|---|---|
| **Bundled app** | `module`/`moduleResolution` = `preserve`/`bundler`; a bundler config | no `.d.ts` duty, no extension juggling; `noEmit`; framework skill owns the rest |
| **Published library** | `exports` / `types` / `files` in `package.json` | `declaration`, explicit return types on every export, `verbatimModuleSyntax`, `exports` map with `types` first [1] |
| **Monorepo** | `workspaces`, `references`, `composite` | project references; each package must emit declarations to be consumed; `isolatedDeclarations` makes that per-file and parallel (TS 5.5) [1] |
| **Node CLI** | `bin`, no bundler, `type: module` | `module: nodenext`, real `.js` extensions in relative imports [1] |
| **Cloudflare Worker** | `wrangler.*` | defer to `workers-best-practices`; here only the type layer applies |
| **Next.js** | `next.config.*` | defer to `nextjs-on-cloudflare`; here only the type layer applies |
| **One-off script** | one file, run directly | `node --strip-types` → `erasableSyntaxOnly: true`, no `enum`/`namespace`/parameter properties [1] |

Two archetypes can coexist (a monorepo of apps and libraries). Detect per package, not per repo.

## Version → toolchain routing

| Compiler | Typed linting available | Notes |
|---|---|---|
| TS 5.x | typescript-eslint (full), Biome `types` domain (`nursery`) | the status quo most repos sit in |
| TS 6.0.x | typescript-eslint — **highest supported** | 6.0 is the transition release: fix deprecations before 7 removes them [1] |
| TS 6.1+ / 7.x | typescript-eslint **not** supported (`peerDependencies: typescript >=4.8.4 <6.1.0`) [6] | linting must be Biome (its own inference, no TS dependency) [4], or syntax-only ESLint |

So the question "should we move to TS 7?" splits cleanly:

- **Repo lints with typescript-eslint** → 7 means losing typed rules today. Say it out loud; offer
  Biome as the fork, or stay on 6.0.x for linting and take 7 in a branch.
- **Repo lints with Biome** → 7 costs nothing on the lint side. Biome parses TypeScript itself and
  lints without the `typescript` package. [4]
- **Repo lints with nothing** → 7 is free; suggest Biome once and move on.

Never upgrade a major TypeScript version to make a type error go away. That is a diagnosis failure
dressed as maintenance.

## Install detection, not installation advice

| Found | Do |
|---|---|
| `@biomejs/biome` | use it. `biome check` for lint+format, `biome ci` in CI [4] |
| `eslint` + `typescript-eslint` | use it. Check the peer range before touching TS [6] |
| `oxlint` | use it as-is; never propose replacing or supplementing it |
| nothing | propose Biome once, for a **new** project. Do not add a linter to an existing repo mid-task |

## Division of labour, per archetype

| Concern | App | Library | Script |
|---|---|---|---|
| type check | `tsc --noEmit` | `tsc --noEmit` in CI + `tsc` for emit | `node --strip-types` or `tsc --noEmit` |
| lint | Biome | Biome | optional |
| declaration emit | n/a | `declaration` (+ `isolatedDeclarations`) | n/a |
| tests | Vitest + `typecheck` | Vitest + `typecheck` + `expectTypeOf` | n/a |
| module format | bundler resolves | `exports` map, ESM-first, CJS compat if required | `"type": "module"` |

## New project baseline

TS 7 + Biome + Vitest, and this is the whole setup:

```bash
npm i -D typescript@latest @biomejs/biome@latest vitest
npx @biomejs/biome init
```

`tsconfig.json` preset per archetype is in `tsconfig.md`. `biome.json` and the CI gates are in
`tooling-ci.md`. Nothing else is required — no `ts-node`, no `ts-jest`, no `tsup` until the project
has a reason.

## Danger signals to report rather than fix

- `"strict": false` with `"strictNullChecks": true` — someone turned strict off one flag at a time.
- `"skipLibCheck": true` everywhere and no CI type check — nothing is verifying the `.d.ts` graph.
- `typescript` pinned to an old major with no upgrade path in the lockfile history.
- Two TypeScript versions in a monorepo (one hoisted, one nested) — the editor and CI disagree.
- `@ts-ignore` count rising across commits (the audit script prints it).

Report these with the number attached ("47 `@ts-ignore` across 12 files"), then ask before acting.

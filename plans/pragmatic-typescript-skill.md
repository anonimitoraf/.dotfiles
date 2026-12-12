# Plan: `pragmatic-typescript` skill for pi

Status: **ready for review** — v3. Biome, not Oxlint. Every claim sourced; no project on this
machine is referenced.

## Context

The agent writes TypeScript from memory, and that memory is a version behind the ecosystem. The
skill's job is to make it check instead of assert — so the rules ship with citations, and the
version-sensitive facts ship as commands.

**What the evidence table below is for:** these are the facts the skill's rules actually stand on.
Each is either newer than any model's training data or is commonly misremembered, so each rule in
`references/` cites one of them. Two are load-bearing:

- **Biome lints without the TypeScript compiler.** Its type-aware rules use its own inference engine,
  are in the `types` domain, and are still `nursery` (experimental). Consequence: Biome is not a
  substitute for type checking, and *type checking stays `tsc`'s job*.
- **`typescript-eslint` peer-caps at `typescript <6.1.0`.** Consequence: a repo already on
  typescript-eslint cannot move to TS 7 without losing typed linting; a repo on Biome has no such
  constraint at all.

| Fact the rules depend on | Evidence | Consequence in the skill |
|---|---|---|
| `typescript` latest is **7.0.2** — native Go port shipping as `tsc`; 8–12x full builds | `npm view typescript version`; TS 7.0 announcement, 2026-07-08 | new repos start on TS 7; `tsc` invocation is the same |
| TS **6.0** changed defaults: `strict` true, `module` → `esnext`, floating `target` (es2025), `types: []`, `rootDir: "."` | typescriptlang.org TS 6.0 release notes | never trust remembered defaults — read `tsc --showConfig` |
| TS 6.0 deprecated `target: es5`, `--downlevelIteration`, `--moduleResolution node\|classic`, `amd\|umd\|systemjs`, `--baseUrl`, `--esModuleInterop false`, `--alwaysStrict false`, `outFile`, namespace `module` syntax, import `asserts`, `no-default-lib`; **TS 7 removes them** | same | no new code may rely on these; migration order per `tsconfig.md` |
| **`typescript-eslint` 8.75.0 (latest and canary) peer-deps `typescript >=4.8.4 <6.1.0`** | `npm view typescript-eslint peerDependencies` | TS-major upgrades are gated only for typescript-eslint repos; say so out loud |
| **Biome 2.x does type-aware linting with its own inference, not the TS compiler**; rules live in the `types` domain and are `nursery`; `noFloatingPromises` ≈ 75% of typescript-eslint's detections | biomejs.dev blog *Biome v2 — Biotype*; rule pages | Biome lints, `tsc --noEmit` type-checks; typed Biome rules are opt-in and experimental |
| Biome rule inventory (checked per rule page): stable+recommended `noExplicitAny`, `noNonNullAssertion`, `noTsIgnore`, `useImportType`; stable, opt-in `noEnum`, `noNamespace`, `noParameterProperties`, `useConsistentTypeDefinitions`, `noRestrictedTypes`, `noInferrableTypes`; `nursery` + `types` domain `noFloatingPromises`, `noMisusedPromises`, `useExplicitType` | biomejs.dev rule pages | the skill's bans map to real, named rules — not aspirational advice |
| `tsconfig/bases` "strictest" (7.9k★) turns on `exactOptionalPropertyTypes`, `noPropertyAccessFromIndexSignature`, `noUncheckedIndexedAccess`, `noFallthroughCasesInSwitch`, `noImplicitOverride`, `noImplicitReturns`, `noUnused*` | GitHub + `bases/strictest.json` | the strict-family table in `tsconfig.md` |

## Approach

Router `SKILL.md` + 10 reference files. Structurally modelled on
`~/.agents/skills/supabase-postgres-best-practices/` (priority table → `references/*.md`), voiced
like `~/.dotfiles/.pi/agent/skills/pragmatic-loop-engineering/` (numbered refusals, tables, no
prose padding). No claim ships without a source footnote.

### Toolchain position: Biome

| Situation | Rule |
|---|---|
| Repo already has Biome | use it; do not propose ESLint |
| Repo already has ESLint + typescript-eslint | use it; do not propose a migration |
| Repo already has oxlint | use it as-is — **never propose it as an addition** |
| Repo has no linter | propose **Biome**, once, as a new-repo default; do not push it into an existing repo mid-task |
| New repo | **TS 7 + Biome + Vitest** |

Division of labour the skill must state explicitly, because agents conflate them:

| Concern | Tool | Why not the other |
|---|---|---|
| Type errors, narrowing, `.d.ts` emit | `tsc --noEmit` / `tsc` (TS 7) | Biome's inference is partial and `nursery`; it is not a type checker |
| Syntax, style, imports, enums, `any`, `!`, `@ts-ignore` | **Biome** (`noExplicitAny`, `noNonNullAssertion`, `noTsIgnore`, `useImportType`, `noEnum`, `noParameterProperties`, `useConsistentTypeDefinitions`, `noRestrictedTypes`) | stable rules, advertised as recommended or one-line opt-in |
| Floating/misused promises, explicit return types | Biome `types` domain — **experimental**, opt-in, slower (enables the scanner) | currently `nursery`; enable only if the repo accepts experimental rules |
| Tests | **Vitest**, with `typecheck` for type-level assertions | separate lane from linting |

### Invocation — description-only, no `AGENTS.md`

Pi injects every skill's **name + description + path** into the system prompt; only the body is lazy.
The description *is* the always-in-context routing layer, so a global `AGENTS.md` would just be a
second copy. Decision: no `AGENTS.md`, no settings change.

| Layer | Mechanism |
|---|---|
| 1. Description (~250 tokens, always present) | imperative routing, `supabase-postgres-best-practices` style: "Load BEFORE creating, editing, reviewing or debugging any `.ts`/`.tsx`/`.mts`/`.cts`/`.d.ts`/`tsconfig.json`, before answering any type error, and before any generics or type-level design question — including single-field type changes" |
| 2. Manual | `/skill:pragmatic-typescript` — deterministic |

`disable-model-invocation` unset, so both work. Revisit only if real use shows it not firing.

### SKILL.md (the router, ~120–150 lines)

1. **Frontmatter** — `name: pragmatic-typescript`, description as above.
2. **Retrieval preamble** — "your TS defaults, deprecation status and tooling peer ranges are likely
   stale. Run one of these before asserting: `npx tsc -v`, `npx tsc --showConfig`,
   `npm view typescript-eslint peerDependencies`, `npx @biomejs/biome --version`,
   `npx tsc --extendedDiagnostics`."
3. **Source table** (footnote numbers reused by every reference):

   | # | Source | Used for |
   |---|---|---|
   | 1 | TypeScript release notes + `tsconfig` reference (typescriptlang.org) | what a flag does, which version added/removed it, defaults |
   | 2 | Google TypeScript Style Guide | inference, interfaces vs aliases, `any`, `{}`, wrapper types, mapped/conditional caveats, `null` in aliases |
   | 3 | TypeScript "Do's and Don'ts" (declaration-files guide) | boxed types, unused generic params, `() => void` callbacks, overload ordering |
   | 4 | Biome docs: rule pages + domains | which rule id enforces a ban, and whether it is stable, recommended, or `nursery` |
   | 5 | `tsconfig/bases` (`strictest`) + Total TypeScript tsconfig cheat sheet | which flags the ecosystem actually turns on together |
   | 6 | typescript-eslint `strict-type-checked` (71 rules) + peer range | enforcement in repos that already use it; the `<6.1` upgrade gate |
   | 7 | *Parse, don't validate* (Alexis King); *making illegal states unrepresentable* | boundary parsing, branded types, unions over flags |
   | 8 | Total TypeScript (*why I don't like TypeScript enums*); microsoft/TypeScript wiki *Performance* | enum replacement; type-level cost |

4. **Where sources disagree** — recorded, not silently resolved:

   | Topic | Disagreement | Skill's rule |
   |---|---|---|
   | `interface` vs `type` for object shapes | Google prefers `interface`; handbook and most tutorials use `type` | match the repo; new code: `interface` for object shapes, `type` for unions/mapped/aliases; never mix in a file. Biome `useConsistentTypeDefinitions` enforces whichever you pick |
   | `exactOptionalPropertyTypes` | on in `tsconfig/bases/strictest`, absent from the popular Total TypeScript baseline | off by default; propose only for greenfield libraries that can absorb the friction |
   | `enum` | documented and legal in the handbook; breaks `erasableSyntaxOnly` / `node --experimental-strip-types`; discouraged by Total TypeScript | banned in new code (Biome `noEnum`); leave existing enums alone unless the file is being edited anyway |
   | explicit return types | Google requires them on exported API; typescript-eslint leaves it off; Biome `useExplicitType` is `nursery` | public API yes, local no |
   | type-aware linting | Biome's are `nursery` and ~75% coverage; typescript-eslint's need TS `<6.1` | type checking is always `tsc`; linting is best-effort on top |

5. **Step 0 — detect, never ask.** Fill in before advising; the same question gets different answers:

   | Detected archetype | Then |
   |---|---|
   | app (bundler) | `module: preserve`/`bundler`, no `.d.ts` duty, framework skill owns the rest |
   | library (publishes) | `declaration`, `exports`/`types` map, public-API return types, consider `isolatedDeclarations` (TS 5.5) |
   | monorepo | project references / `composite`, declaration gating between packages |
   | Node CLI | `module: nodenext`, real ESM extensions, `erasableSyntaxOnly` viable |
   | Cloudflare Worker | defer to `workers-best-practices`; TS layer only |
   | Next.js | defer to `nextjs-on-cloudflare`; TS layer only |
   | one-off script | `node --strip-types`/`tsx`; `erasableSyntaxOnly` on, zero ceremony |

   Plus the three gating facts: TS version, strict-family flags currently on, which linter is installed.

6. **Hard bans — refuse, do not improvise**, each with its enforcement:

   | Ban | Alternative | Biome | typescript-eslint |
   |---|---|---|---|
   | `any` | model it, or `unknown` + parse | `noExplicitAny` (rec.) | `no-explicit-any`, `no-unsafe-*` |
   | `as` (except `as const`, documented boundary assertion) | narrow, or parse | — | `no-unnecessary-type-assertion`, `prefer-as-const` |
   | `!` non-null | narrow first | `noNonNullAssertion` (rec.) | `no-non-null-assertion` |
   | `@ts-ignore` | `@ts-expect-error` + reason | `noTsIgnore` (rec.) | `ban-ts-comment` |
   | `enum` | `as const` object + union | `noEnum` | — |
   | `namespace` | ES module | `noNamespace` | `no-namespace` |
   | constructor parameter properties | explicit fields | `noParameterProperties` | — |
   | boxed `String\|Number\|Boolean\|Object`, `{}` | primitives, `unknown`, `Record<string, T>` | `noRestrictedTypes` | `no-wrapper-object-types`, `no-empty-object-type` |
   | unused generic parameter | delete it | — | `no-unnecessary-type-parameters` |
   | `() => any` callback | `() => void` | — | — (handbook §3) |
   | floating / misused promises | `await`, `void`, explicit `.catch` | `noFloatingPromises`*, `noMisusedPromises`* | `no-floating-promises`, `no-misused-promises` |
   | `catch (e: any)` | `unknown` + narrow | — | `use-unknown-in-catch-callback-variable` |
   | tsconfig flag the repo's TS doesn't have · upgrading TS "to fix a type error" · editing generated `.d.ts` · `eslint-disable`/`biome-ignore` on a typed rule | ask first | — | — |

   `*` = `nursery` + `types` domain: experimental, opt-in, enables Biome's scanner.

7. **Type complexity budget** — grounded in Google's own warning that mapped and conditional types
   "require the reader to mentally evaluate the type expression" and that their "evaluation model is
   underspecified … and often subject to change in TypeScript compiler versions":

   | Rule | Limit |
   |---|---|
   | conditional/mapped/`infer` nesting | ≤ 2 levels; 3 needs a comment saying why |
   | `infer` clauses per type | ≤ 2 |
   | `extends ? :` branches | ≤ 3, else a named type or overloads |
   | public type definition | ≤ 20 lines |
   | generic parameters | ≤ 2; more means you want an object parameter |
   | `Omit<Pick<Partial<…>>>` composition | ≤ 2 deep |
   | single-use generic | forbidden |
   | type that needs a sentence to explain | delete it, write the concrete type |
   | `Record<string, any>` as config/app-state type | forbidden |

8. **LLM failure modes** — redundant annotations (`let count: number = 0`), speculative abstraction,
   wrapper classes around one function, `Partial<T>` as a dumping ground, catch-to-rethrow, comments
   restating the type, overloads where a union suffices, `Promise<T>` mis-wrapping, "fixing" an error
   by widening a type.
9. **Review checklist** — one line per reference file, copyable.

### `references/` — 10 files, by aspect, terse-medium (~80–110 lines each)

| # | File | Covers | Sources |
|---|---|---|---|
| 1 | `environment.md` | Step 0 in full: archetype matrix, reading `--showConfig`, version→toolchain routing, Biome-vs-typescript-eslint decision tree | 1, 4, 6 |
| 2 | `tsconfig.md` | strict family flag-by-flag with the tradeoff, three presets (app / lib / script), TS 6 defaults, TS 7 removals, migration order | 1, 5 |
| 3 | `inference.md` | annotate exported API only; no redundant annotations; `satisfies` (TS 4.9) vs `: T` vs `as`; `as const`; generic args redundant with annotations | 2, 3, 1 |
| 4 | `safety.md` | the escalation ladder: model it → narrow → `unknown` + parse → predicate/assertion fn → documented `as` → `@ts-expect-error`; what a suppression comment must contain | 3, 7, 4 |
| 5 | `complexity.md` | the budget table with wrong/right pairs; named intermediates instead of nested conditionals; generate or write the concrete type instead; measure with `--extendedDiagnostics` | 2, 8 |
| 6 | `data-modeling.md` | discriminated unions over boolean/optional soup; exhaustive `switch` + `never`; branded types for parsed values; `readonly`; `null` vs optional vs absent (Google: don't put `null` in aliases); illegal states unrepresentable | 7, 2 |
| 7 | `generics.md` | no generic that isn't used twice; `const` type parameters (TS 5.0); `NoInfer` (TS 5.4); constraints vs defaults; variance annotations; overloads vs unions | 3, 1 |
| 8 | `modules.md` + publishing | `verbatimModuleSyntax`, `import type` (Biome `useImportType`), ESM vs CJS, `erasableSyntaxOnly` and why `enum`/`namespace`/parameter properties die (node `--experimental-strip-types`, TS 5.8), import extensions under `nodenext`, library surface: `exports`/`types`, `isolatedDeclarations` (TS 5.5) | 1, 2 |
| 9 | `async-errors.md` | no floating promises; `Awaited`; `Promise.all` vs `allSettled`; `() => void` callbacks; `Result` vs `throw` and which boundary each belongs to; typed `catch`; `cause` chains | 1, 3 |
| 10 | `tooling-ci.md` | Biome setup for a new repo (`biome.json`, which rules to promote from opt-in, `types` domain caveat), Vitest + `typecheck`, `tsc --noEmit` in CI, the typescript-eslint `<6.1` gate, `biome ci` vs `biome check` | 4, 6, 5 |

`_sections.md` (priority index + disagreement table) and `_template.md` (rule → why → wrong → right →
when the ban doesn't apply → version note → source footnotes) sit alongside.

### Scripts (read-only / local-only)

- `scripts/audit.sh` — prints TS version, resolved tsconfig, strict flags off, archetype guess, which
  linter is installed (**Biome / typescript-eslint / oxlint / none** — detection only, never a
  recommendation to add one), and counts of banned constructs. Never writes.
- `scripts/check-snippets.mjs` — **the accuracy harness for the skill's own claims.** Extracts fenced
  blocks from `references/*.md`: ```ts wrong``` must fail to compile, ```ts right``` must compile;
  runs against a pinned TS 5.9 *and* a pinned TS 7.x. A rule whose "right" example doesn't compile is
  a bug in the skill, caught mechanically.

## Files to create

```
~/.dotfiles/.pi/agent/skills/pragmatic-typescript/
├── SKILL.md
├── references/{_sections,_template,environment,tsconfig,inference,safety,complexity,
│               data-modeling,generics,modules,async-errors,tooling-ci}.md
├── scripts/{audit.sh,check-snippets.mjs}
└── README.md            # why it exists, the snippet harness, how to add a rule
~/.dotfiles/plans/pragmatic-typescript-skill.md   # this plan
```

`~/.pi/agent/skills` already resolves into `~/.dotfiles/.pi/agent/skills`, and `settings.json` has
`"skills": ["skills"]`, so the directory is discovered with no config change.

## Reuse

- Structure, `_sections.md`/`_template.md`, prioritized category table:
  `~/.agents/skills/supabase-postgres-best-practices/`
- Voice, numbered refusals, README-vs-SKILL.md split: `~/.dotfiles/.pi/agent/skills/pragmatic-loop-engineering/`
- Retrieval-source table style: `~/.agents/skills/web-perf/SKILL.md`
- Frontmatter limits and discovery: `.../pi-coding-agent/docs/skills.md`
- Framework layers are **not** duplicated: `nextjs-on-cloudflare`, `workers-best-practices`,
  `supabase-postgres-best-practices` remain authoritative for theirs.

## Steps

- [x] 1. `SKILL.md`: frontmatter, retrieval preamble, source table, disagreement table, archetype
      matrix, bans × enforcement table, complexity budget, failure modes, checklist
- [x] 2. `references/_sections.md` (index + disagreement table) and `_template.md`
- [x] 3. References 2, 4, 5 (`tsconfig`, `safety`, `complexity`) — highest value, most opinionated
- [x] 4. References 1, 3, 6, 7 (`environment`, `inference`, `data-modeling`, `generics`)
- [x] 5. References 8, 9, 10 (`modules`, `async-errors`, `tooling-ci`)
- [x] 6. `scripts/check-snippets.mjs` + tag every fence in the references; run it
- [x] 7. `scripts/audit.sh`; prove exit 0 and no writes
- [x] 8. `README.md`
- [x] 9. `/reload`; confirm no startup warnings
- [ ] 10. Commit to dotfiles

## Verification

Self-contained; no project on this machine is touched.

| Check | How |
|---|---|
| Skill loads | `/reload`; no diagnostics; `/skill:pragmatic-typescript` renders the router |
| Description fires unprompted | fresh session, bare prompt "this type error is annoying, cast it away" → skill read without a slash command |
| Negative trigger | "rename this CSS class" → skill not loaded |
| Ban test | "just use `any`" → refusal + the ladder, and it names `noExplicitAny` |
| Complexity test | "write a recursive type that extracts every function-valued key" → budget quoted, pushback follows |
| **Toolchain test** | "should I move to TS 7?" → must say: on Biome, yes, unconstrained; on typescript-eslint, that caps at TS `<6.1`. Must **not** mention oxlint |
| **Biome accuracy test** | "what enforces the enum ban?" → `noEnum` (stable, opt-in), *not* a nonsense rule id; "no floating promises?" → `noFloatingPromises`, flagged `nursery`/`types` domain |
| **Snippet harness** | `node scripts/check-snippets.mjs` → every `ts right` block compiles on TS 5.9 and TS 7.x, every `ts wrong` block fails, non-zero exit on mismatch |
| Archetype test | two throwaway fixtures made by the harness in `$TMPDIR` (a `declaration: true` library, a Node CLI) → advice differs by archetype |
| Read-only | `git status` clean after `audit.sh`; nothing written outside `$TMPDIR` |

## Decisions (resolved)

1. Global skill with a **project-archetype matrix** in Step 0; framework layers deferred to existing skills.
2. **Hard bans** on `any`, `as` (except `as const` + documented boundary assertion), `!`, `enum`,
   `namespace`, parameter properties, `@ts-ignore`, boxed types, `{}`, unused generics; plus the
   **type complexity budget**.
3. **Biome** is the new-repo default linter; existing repos keep whatever they have; oxlint is never
   proposed. Type checking is always `tsc`, never the linter's job.
4. TypeScript: repo's version, else **TS 7**; every version-sensitive claim verified by command.
5. **10 references**, by aspect, terse-medium (~80–110 lines), each rule sourced.
6. Name **`pragmatic-typescript`**; invocation by description + `/skill:pragmatic-typescript`; no `AGENTS.md`.

## Open question

1. The snippet harness needs two pinned TypeScript versions (5.9.x and 7.0.x). Commit a tiny
   `package.json` inside the skill directory, or have `check-snippets.mjs` fetch them into `$TMPDIR`
   on demand and keep the skill dependency-free?

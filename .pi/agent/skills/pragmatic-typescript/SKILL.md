---
name: pragmatic-typescript
description: Load BEFORE creating, editing, reviewing or debugging any TypeScript — any .ts/.tsx/.mts/.cts/.d.ts file, any tsconfig.json, any type error, any generics or type-level design question, and any TypeScript version or linting decision, including single-field type changes. Enforces hard bans (any, as, !, enum, @ts-ignore, type-level cleverness), a type complexity budget, and per-archetype rules for apps, libraries, monorepos, CLIs and scripts.
---

# pragmatic-typescript

Type checking is `tsc`'s job. Linting is Biome's (or whatever the repo already uses). Neither one
substitutes for thinking about the types.

Read a file from `references/` when the table in *Categories* sends you there. Do not read all ten.

## Retrieve, do not recall

Your defaults for TypeScript are probably a version behind. TS 6.0 changed `strict`, `module`,
`target`, `types` and `rootDir` defaults; TS 7 removed everything 6.0 deprecated; lint tooling moves
faster than release notes. Run a command before you state a fact about any of it:

```bash
npx tsc -v                                # which compiler am I advising about?
npx tsc --showConfig                      # resolved config, not what you assumed
npm view typescript-eslint peerDependencies   # typed-linting version ceiling
npx @biomejs/biome --version              # if Biome is in play
npx tsc --noEmit --extendedDiagnostics    # where the time actually goes
```

## Sources

Every rule below and in `references/` carries a bracket number pointing here. If a claim has no
source, do not make it.

| # | Source | Used for |
|---|---|---|
| 1 | TypeScript release notes + tsconfig reference — https://www.typescriptlang.org/docs/handbook/release-notes/ · https://www.typescriptlang.org/tsconfig/ | what a flag does, which version added or removed it, current defaults |
| 2 | Google TypeScript Style Guide — https://google.github.io/styleguide/tsguide.html | inference, interfaces vs aliases, `any`, `{}`, wrapper types, mapped/conditional caveats, `null` in aliases |
| 3 | TypeScript "Do's and Don'ts" — https://www.typescriptlang.org/docs/handbook/declaration-files/do-s-and-don-ts.html | boxed types, unused generic parameters, `() => void` callbacks, overload ordering |
| 4 | Biome rules and domains — https://biomejs.dev/linter/rules/ · https://biomejs.dev/linter/domains/ | which rule id enforces a ban, and whether it is stable, recommended, or `nursery` |
| 5 | `tsconfig/bases` strictest — https://github.com/tsconfig/bases · Total TypeScript tsconfig cheat sheet — https://www.totaltypescript.com/tsconfig-cheat-sheet | which flags the ecosystem turns on together |
| 6 | typescript-eslint `strict-type-checked` (71 rules) + peer range — https://typescript-eslint.io/ | enforcement in repos that already use it; the TS-version gate |
| 7 | *Parse, don't validate* — https://lexi-lambda.github.io/blog/2019/11/05/parse-don-t-validate/ | boundary parsing, branded types, illegal states |
| 8 | Total TypeScript *why I don't like TypeScript enums* — https://www.totaltypescript.com/why-i-dont-like-typescript-enums · microsoft/TypeScript wiki *Performance* — https://github.com/microsoft/TypeScript/wiki/Performance | enum replacement; type-level cost |

## Step 0 — detect, never ask

Fill this in from the repo before advising. The same question gets opposite answers per row.

| Archetype (how to tell) | Then |
|---|---|
| **app**, bundled (`module`/`moduleResolution` = `preserve`/`bundler`) | no `.d.ts` duty; framework skill owns the framework layer |
| **library**, publishes (`package.json` has `exports`/`types`/`files`) | `declaration`, public-API return types, consider `isolatedDeclarations` [1] |
| **monorepo** (workspaces, `references`) | `composite` + project references; declarations gate packages |
| **Node CLI** (`bin`, no bundler) | `module: nodenext`, real `.js` extensions in imports |
| **Cloudflare Worker** (`wrangler.*`) | defer to `workers-best-practices`; this skill owns only the type layer |
| **Next.js** (`next.config.*`) | defer to `nextjs-on-cloudflare`; this skill owns only the type layer |
| **one-off script** (single file, run directly) | `node --strip-types` → `erasableSyntaxOnly` on, zero ceremony |

Plus the three facts that gate everything else: **TS version**, **strict-family flags currently on**,
**which linter is installed**. `scripts/audit.sh <dir>` prints all of it in one screen.

## Toolchain: detect, then fit in

| Repo has | You do |
|---|---|
| Biome | use it; never propose ESLint |
| ESLint + typescript-eslint | use it; never propose a migration |
| oxlint | use it as-is; never propose it as an addition |
| nothing | propose **Biome** once, as a default — do not push it into an existing repo mid-task |
| new project | **TS 7 + Biome + Vitest** |

| Concern | Tool | Why not the other |
|---|---|---|
| type errors, narrowing, `.d.ts` | `tsc --noEmit` | Biome's inference is partial and `nursery`; it is not a type checker [4] |
| syntax, style, imports, `any`, `!`, `@ts-ignore`, `enum` | Biome stable rules | `noExplicitAny`, `noNonNullAssertion`, `noTsIgnore`, `useImportType` are recommended; `noEnum`, `noNamespace`, `noParameterProperties`, `useConsistentTypeDefinitions`, `noRestrictedTypes` are stable and opt-in [4] |
| floating / misused promises, explicit return types | Biome `types` domain — **experimental**, enables the scanner | `noFloatingPromises`, `noMisusedPromises`, `useExplicitType` are `nursery` [4] |
| tests | Vitest, `typecheck` for type-level assertions | different lane from linting |

Detail and config: `references/tooling-ci.md`. The one upgrade fact to state out loud:
**typescript-eslint peer-deps `typescript <6.1.0`**, so a repo using it cannot move to TS 7 without
losing typed linting. A repo on Biome has no such constraint. [6][4]

## Hard bans — refuse, do not improvise

Stop and say why instead of writing the code. Each row names its enforcement.

| Ban | Instead | Biome | typescript-eslint |
|---|---|---|---|
| `any` | model the type, or `unknown` + parse | `noExplicitAny` | `no-explicit-any`, `no-unsafe-*` |
| `as` — except `as const` and one documented boundary assertion | narrow, or parse | — | `no-unnecessary-type-assertion`, `prefer-as-const` |
| `!` non-null assertion | narrow first | `noNonNullAssertion` | `no-non-null-assertion` |
| `@ts-ignore` | `@ts-expect-error` + a reason | `noTsIgnore` | `ban-ts-comment` |
| `enum` | `as const` object + union type | `noEnum` | — |
| `namespace` with runtime code | ES module | `noNamespace` | `no-namespace` |
| constructor parameter properties | explicit fields | `noParameterProperties` | — |
| boxed `String`/`Number`/`Boolean`/`Object`, bare `{}` | primitives, `unknown`, `Record<string, T>` | `noRestrictedTypes` | `no-wrapper-object-types`, `no-empty-object-type` |
| unused generic parameter | delete it | — | `no-unnecessary-type-parameters` |
| `() => any` callback | `() => void` | — | — [3] |
| floating / misused promise | `await`, `void`, explicit `.catch` | `noFloatingPromises`*, `noMisusedPromises`* | `no-floating-promises`, `no-misused-promises` |
| `catch (e: any)` | `unknown` + narrow | — | `use-unknown-in-catch-callback-variable` |
| a tsconfig flag the repo's TS lacks · upgrading TS "to fix a type error" · editing generated `.d.ts` · silencing a typed rule | ask the human first | — | — |

`*` nursery + `types` domain: experimental, opt-in, slower. Do not enable it as a side effect.

## Type complexity budget

Google's own warning: mapped and conditional types "require the reader to mentally evaluate the type
expression", and their "evaluation model … is underspecified … and often subject to change in
TypeScript compiler versions". [2] So:

| Rule | Limit |
|---|---|
| conditional / mapped / `infer` nesting | ≤ 2 levels; 3 needs a comment saying why |
| `infer` clauses per type | ≤ 2 |
| `extends ? :` branches | ≤ 3, else a named type or overloads |
| public type definition | ≤ 20 lines |
| generic parameters | ≤ 2; more means you want an object parameter |
| `Omit<Pick<Partial<…>>>` composition | ≤ 2 deep |
| single-use generic | forbidden |
| a type that needs a sentence to explain | delete it, write the concrete type |
| `Record<string, any>` as a config or app-state type | forbidden |

Full wrong/right pairs: `references/complexity.md`.

## Categories — read one when the situation matches

| Pri | File | Read it when |
|---|---|---|
| 1 | `references/tsconfig.md` | touching compiler options, starting a project, or a flag question comes up |
| 2 | `references/safety.md` | about to write `any`, `as`, `!`, `@ts-expect-error`, or being asked to |
| 3 | `references/complexity.md` | writing a conditional/mapped type, or reviewing type-level cleverness |
| 4 | `references/data-modeling.md` | designing types for real data: states, IDs, optionality, boundaries |
| 5 | `references/inference.md` | deciding what to annotate, `satisfies` vs `as` vs `: T` |
| 6 | `references/modules.md` | imports/exports, ESM vs CJS, `.d.ts`, library publishing |
| 7 | `references/generics.md` | an API got generic, or inference behaves unexpectedly |
| 8 | `references/async-errors.md` | promises, `await`, error handling, `Result` vs `throw` |
| 9 | `references/environment.md` | Step 0 in full; version → toolchain routing |
| 10 | `references/tooling-ci.md` | setting up Biome/Vitest/CI, or a linting decision |

## Where sources disagree — say so, do not pick silently

| Topic | Disagreement | Rule here |
|---|---|---|
| `interface` vs `type` | Google prefers `interface` for object shapes [2]; handbook and most tutorials use `type` [1] | match the repo. New code: `interface` for object shapes, `type` for unions/mapped/aliases; never mix in a file. Biome `useConsistentTypeDefinitions` enforces the choice [4] |
| `exactOptionalPropertyTypes` | on in `tsconfig/bases/strictest` [5], absent from the popular cheat-sheet baseline [5] | off by default; propose only for a greenfield library that can absorb the friction |
| `enum` | documented and legal [1]; breaks `erasableSyntaxOnly` and `node --strip-types` [1]; discouraged [8] | banned in new code (`noEnum`); leave existing enums alone unless already editing the file |
| explicit return types | Google requires them on exported API [2]; typescript-eslint leaves it off; Biome's `useExplicitType` is `nursery` [4] | public API yes, local no |
| type-aware linting | Biome's are `nursery`, ~75% of typescript-eslint's coverage [4]; typescript-eslint's need TS `<6.1` [6] | type checking is always `tsc`; linting is best-effort on top |

## LLM failure modes — the ones a reviewer deletes on sight

1. Redundant annotations: `let count: number = 0`, `const x: string = "a"`. [2]
2. Speculative abstraction: an interface with one implementation, a generic with one caller.
3. Wrapper class around a single function; `Manager`/`Service` names with no state.
4. `Partial<T>` used as a dumping ground instead of a real state type.
5. `catch (err) { throw err; }` — no value added, stack noise added.
6. Comments restating the type: `// the user id` above `id: string`.
7. Overloads where a union parameter would do. [3]
8. `Promise<Promise<T>>`-shaped thinking: `async` functions returning `Promise<T>` instead of `T`.
9. "Fixing" a type error by widening (`any`, `unknown`, `| undefined`) instead of narrowing the truth.
10. Adding a tsconfig flag to silence an error that is pointing at real code.

## Review checklist

```
[ ] tsc --noEmit clean (not just "no red squiggles in the editor")
[ ] no new any / as / ! / @ts-ignore / enum / namespace / parameter properties
[ ] every boundary (request, env, JSON, file) parsed, not asserted
[ ] optionality: absent vs null vs empty distinguished, not lumped
[ ] unions discriminated; switch exhaustive with never
[ ] no type that needs a sentence to explain; budget table respected
[ ] exported API has explicit return types; locals rely on inference
[ ] promises awaited, voided or caught — none floating
[ ] imports type-only where possible; no CJS/ESM mixing
[ ] linter is the repo's own; no migration proposed without being asked
```

`references/_sections.md` indexes the rule files. `references/_template.md` is the shape a new rule
takes. `scripts/check-snippets.mjs` compiles every example in `references/` to prove the book is not
lying.

# Rule index

Read `SKILL.md` first. This file is the map: which reference answers which question, in what order,
and where the sources disagree.

## Priority

| Pri | File | Impact | Question it answers |
|---|---|---|---|
| 1 | `tsconfig.md` | CRITICAL | Which flags does this project need, and what does each one cost? |
| 2 | `safety.md` | CRITICAL | How do I get past a type error without lying to the compiler? |
| 3 | `complexity.md` | CRITICAL | Is this type definition too clever, and what do I write instead? |
| 4 | `data-modeling.md` | HIGH | How do I model real data so illegal states cannot be built? |
| 5 | `inference.md` | HIGH | What do I annotate, and when is `satisfies` the answer? |
| 6 | `modules.md` | HIGH | ESM vs CJS, type-only imports, `.d.ts`, publishing a library |
| 7 | `generics.md` | MEDIUM | Does this API need a generic, and how many? |
| 8 | `async-errors.md` | MEDIUM | Promises, floating rejections, `Result` vs `throw` |
| 9 | `environment.md` | MEDIUM | Which archetype is this repo, and which toolchain version pairs with it? |
| 10 | `tooling-ci.md` | LOW-MEDIUM | Biome, Vitest, CI gates, linting decisions |

Rule prefixes are not used; each file is one aspect. A rule that belongs to two aspects lives in the
higher-priority file and is linked from the other.

## Where sources disagree

Recorded, not silently resolved. Full table with the rules this skill adopts is in `SKILL.md`.

| Topic | Disagreement |
|---|---|
| `interface` vs `type` for object shapes | Google [2] prefers `interface`; handbook and tutorials use `type` [1] |
| `exactOptionalPropertyTypes` | on in `tsconfig/bases/strictest` [5]; absent from the common cheat-sheet baseline [5] |
| `enum` | legal in the handbook [1]; incompatible with `erasableSyntaxOnly` [1]; discouraged [8] |
| explicit return types | Google requires them on exported API [2]; typescript-eslint leaves it off; Biome's rule is `nursery` [4] |
| type-aware linting | Biome: `nursery`, ~75% coverage, own inference [4]; typescript-eslint: full coverage but TS `<6.1` [6] |
| `noUncheckedIndexedAccess` | on in both popular baselines [5], but it is the flag most likely to be "temporarily" turned off in practice |

## Code fences are executable

Every reference file tags its examples so `scripts/check-snippets.mjs` can verify them:

| Fence | Meaning |
|---|---|
| ```` ```ts right ```` | must compile, on TS 5.9 and TS 7.x |
| ```` ```ts wrong ```` | must fail to compile |
| ```` ```ts anti ```` | the banned pattern — must compile, because the point is that the compiler will **not** save you |
| ```` ```ts right min=5.0 ```` | only checked on compilers ≥ 5.0 |
| ```` ```ts wrong max=5.9 ```` | only checked on compilers ≤ 5.9 |
| ```` ```ts ```` or ```` ```ts ignore ```` | illustrative; not compiled (fragments, shapes, config) |

A rule whose `right` example does not compile is a bug in this skill, and the harness is what catches
it. An `anti` example that *fails* to compile is also a bug: the ban is claimed to be invisible to the
compiler, so the harness holds us to that claim.

See `_template.md` for the shape a rule must take.

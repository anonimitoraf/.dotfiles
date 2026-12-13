# Plan: `typescript-best-practices` skill for pi

Status: **draft / gathering decisions** — questions for you at the bottom.

## Context

You write TypeScript across several repos (`~/foss/*`, `~/personal/*`, `~/games/*`) and the
existing `tsconfig.json` files there are stock boilerplate — the vscode-generated one in
`personal/skerrick/server` has `"strict": false`, `noImplicitAny: false`, `moduleResolution: "node"`,
`target: ES6`. So the agent cannot infer your standards from the code; it currently defaults to
whatever "TypeScript best practice" it remembers, which is stale.

The goal: a skill that loads automatically when TypeScript work shows up, so the agent stops
generating the usual LLM TypeScript sludge (`any` escape hatches, redundant annotations,
`as` casts, `enum`, `!`, over-generic wrappers) and instead checks the repo's actual TS version
and tsconfig before advising.

### Why this needs a skill and not a memory file

The TypeScript ecosystem has moved. Verified against the registry and docs today:

| Fact | Evidence |
|---|---|
| `typescript` latest is **7.0.2** — the native Go port, shipping as `tsc`; 8–12x faster full builds; `7.1.1-rc` and `7.2.0-dev` exist | `npm view typescript version`; devblogs TS 7.0 announcement (2026-07-08) |
| TS **6.0** flipped defaults and deprecated a pile of flags: `strict` true, `module` → `esnext`, floating `target` (es2025), `types: []`, `rootDir: "."` | typescriptlang.org TS 6.0 release notes |
| TS 6.0 deprecated: `target: es5`, `--downlevelIteration`, `--moduleResolution node/classic`, `amd`/`umd`/`systemjs`, `--baseUrl`, `--esModuleInterop false`, `--alwaysStrict false`, `outFile`, namespace `module` syntax, `asserts` on imports, `no-default-lib` | same |
| TS 7 **removes** every one of those deprecated options | same ("TypeScript 7.0 will not support any of these") |
| **`typescript-eslint` 8.75.0 (latest, incl. canary) peer-depends on `typescript >=4.8.4 <6.1.0`** — typed lint rules are unavailable on TS 6.1+/7 today | `npm view typescript-eslint peerDependencies` |
| `oxlint` 1.97.0, `@biomejs/biome` 2.6.10 are the Rust-based alternatives | npm |

That last row is the important one: an agent that "helpfully" upgrades a repo to TS 7 to get speed
silently loses type-aware linting. No amount of pre-trained knowledge gives you that; it has to be
retrieved. So the skill is built **retrieval-first**, the same way your `web-perf` skill is.

## Approach

A **router + reference library** skill, modelled on the shape of
`~/.agents/skills/supabase-postgres-best-practices/` (SKILL.md routes by category priority →
`references/*.md` carry the detail), written in the terse, table-driven, hard-rules voice of your own
`~/.dotfiles/.pi/agent/skills/pragmatic-loop-engineering/SKILL.md`.

Rationale for progressive disclosure: a single monolithic SKILL.md gets truncated or ignored; a
25-line router with a "which file to read for this situation" table keeps the trigger cost low and
puts the full rules in context only for the category that matters.

### SKILL.md (the router, ~90–120 lines)

1. **Frontmatter** — `name: typescript-best-practices`, a routing description that fires on:
   writing/reviewing/changing `.ts`/`.tsx`/`.mts`/`.cts`, `tsconfig.json`, `.d.ts`, type errors,
   `tsc`/`tsgo` config, migrating TS versions, "this `any`", generics, "why won't this narrow".
2. **Retrieval-first preamble** — "your knowledge of TS defaults, flag deprecations and tooling
   peer ranges is likely stale; verify before asserting". Table of sources + the exact commands
   (`npx tsc -v`, `npx tsc --showConfig`, `npm view typescript-eslint peerDependencies`).
3. **Step 0: detect the environment** (this is the differentiator) — read the nearest
   `tsconfig.json`, get the TS version, note `strict`/`module`/`moduleResolution`/`verbatimModuleSyntax`/
   `erasableSyntaxOnly`, note whether it's a library (emits `.d.ts`) or an app. Rules for what to
   advise differ per (version × app|lib × bundler|node) cell.
4. **Hard rules** — a short "refuse, do not improvise" list in the pragmatic-loop style, e.g. never
   introduce `any`/`as`/`!`/`@ts-ignore` to silence a real error, never upgrade the TS major
   without flagging the lint-tooling consequence, never add a flag to tsconfig that the repo's TS
   version doesn't have, never edit generated `.d.ts`.
5. **Category table by priority** — the 10 reference files, each with impact + "read when".
6. **LLM failure modes** — the section I expect to earn its keep: the specific patterns agents
   emit that a human reviewer immediately deletes.
7. **Review checklist** — copyable, terse, one line per category.

### `references/` — 10 files, each with wrong/right code

| # | File | Covers |
|---|---|---|
| 1 | `tsconfig-baseline.md` | strict family (`strict`, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`, `noImplicitOverride`, `noPropertyAccessFromIndexSignature`), app vs lib vs monorepo presets, TS6 defaults, TS7 removals |
| 2 | `inference-and-annotations.md` | annotate boundaries only, never annotate what inference gives you, `satisfies` vs `as` vs `: T`, `as const`, return-type policy |
| 3 | `safety-escapes.md` | the escalation ladder: model it properly → narrow → `unknown` + parse → `asserts`/predicate → `as` (with comment) → `@ts-expect-error` (never `@ts-ignore`); why `any` is banned and `unknown` is not |
| 4 | `types-as-design.md` | discriminated unions over boolean/optional soup, exhaustive `switch` with `never`, branded/opaque types, `readonly`, nullable vs optional, model states as data |
| 5 | `generics.md` | no unnecessary generics (infer from args), `const` type parameters, `NoInfer`, constraints vs defaults, variance annotations, overloads vs unions |
| 6 | `modules-and-runtime.md` | `verbatimModuleSyntax`, `import type`, `erasableSyntaxOnly` (kills `enum`/`namespace`/parameter properties), ESM extensions, `nodenext`/`bundler`, what dual-publish requires |
| 7 | `async-and-errors.md` | no floating promises, `Awaited`, `Promise.all` vs `allSettled` typing, `Result` vs `throw` and where each belongs, typed `catch`, no `catch (e: any)` |
| 8 | `declarations-and-libraries.md` | `isolatedDeclarations`, public API surface, `.d.ts` authoring, `types`/`exports` in package.json, api-extractor/tsdown |
| 9 | `build-perf-and-diagnostics.md` | `tsc --noEmit`/`--extendedDiagnostics` as the measure, type-level perf traps (deep conditionals, huge unions, `keyof` over big objects), project references, TS7 parallel build |
| 10 | `tooling-ci.md` | eslint+typescript-eslint vs oxlint vs biome, the **TS 6.1+/7 peer ceiling** and the TS6-for-lint / TS7-for-typecheck split, `tsc --noEmit` in CI, vitest `typecheck`, format-only-on-save |

### Optional `scripts/audit.sh`

Non-mutating, read-only repo audit: prints TS version, resolved tsconfig, which strict-family flags
are off, count of `any` / `as ` / non-null `!` / `@ts-ignore` / `enum` occurrences, and the tsc error
count. Useful as a "where does this repo actually stand" opener before touching anything, and as
evidence for your loop skill. Deliberately read-only so it never counts as a change.

## Files to create

```
~/.dotfiles/.pi/agent/skills/typescript-best-practices/
├── SKILL.md
├── references/{_sections,_template,*.md}   # 10 rule files + index + template
└── scripts/audit.sh                        # optional, read-only
```

`~/.pi/agent/skills` is a symlink to `~/.dotfiles/.pi/agent/skills`, and `settings.json` already has
`"skills": ["skills"]`, so a new directory here is discovered with no config change (same mechanism
`pragmatic-loop-engineering` uses).

## Reuse

- Structure + `_sections.md` / `_template.md` convention: `~/.agents/skills/supabase-postgres-best-practices/`
- Voice, hard-rules block, "read X next to this file only if…": `~/.dotfiles/.pi/agent/skills/pragmatic-loop-engineering/SKILL.md`
- Retrieval-first table style: `~/.agents/skills/web-perf/SKILL.md`
- Skill format constraints (name ≤64 chars, description ≤1024, frontmatter fields):
  `.../pi-coding-agent/docs/skills.md`

## Steps

- [ ] 1. Confirm the decisions below (scope, enforcement, toolchain, version policy, install target)
- [ ] 2. Write `SKILL.md` router: frontmatter, retrieval table, step 0 env detection, hard rules,
      category table, LLM failure modes, review checklist
- [ ] 3. Write `references/_sections.md` + `_template.md`
- [ ] 4. Write reference files in priority order (1→10), each: why it matters → wrong code →
      right code → the version caveat (TS5.x vs 6 vs 7)
- [ ] 5. Write `scripts/audit.sh` (read-only) and run it against 2–3 of your repos
- [ ] 6. Validate: `/reload`, then `/skill:typescript-best-practices` and check the description
      triggers on a plain "fix this type error" prompt without slash command
- [ ] 7. Dry-run the skill on a real file: `personal/skerrick/server` (stock TS) and
      `personal/make-the-west-marginal` (Next/TS) — does the advice change per environment?
- [ ] 8. Commit to dotfiles (`git -C ~/.dotfiles add .pi/agent/skills/typescript-best-practices plans/`)

## Verification

- `pi` startup diagnostics show the skill without warnings; `/skill:typescript-best-practices` loads
- Negative test: a prompt that should *not* fire it (e.g. "rename this CSS class") doesn't
- Environment test: ask the same TS question against `skerrick/server` (`strict:false`, TS?) and
  `make-the-west-marginal` (`strict:true`, Next, `moduleResolution: bundler`) — answers must differ
- Version test: ask "should I upgrade to TS 7?" — must mention the typescript-eslint peer ceiling
- Audit script test: `bash scripts/audit.sh ~/personal/make-the-west-marginal` exits 0, mutates nothing

## Open questions

1. **Scope** — apps only, or also library/`.d.ts` publishing (file 8) and React/Next specifics?
2. **Enforcement** — advisory, or hard bans on `any` / `as` / `!` / `enum` / `@ts-ignore` with an
   explicit escape-hatch protocol (comment + reason)?
3. **Toolchain** — which do you actually use: eslint+typescript-eslint, oxlint, biome, none?
   vitest? This decides file 10's content.
4. **Version policy** — recommend TS 7 (fast, but no typed linting yet), stay on 6.0.x, or
   "match the repo, and say when a suggestion needs a newer TS"?
5. **Size** — 10 reference files with code examples (recommended), or one compact SKILL.md?
   Include the read-only `audit.sh`?
6. **Name** — `typescript-best-practices` (explicit, longer in the prompt) or `typescript` (short,
   reads nicer as `/skill:typescript`)?

# tsconfig — what to turn on, and what each flag costs

Compiler options are the cheapest type safety available: one line, no code churn, catches a class of
bug forever. The cost is always in the false positives it creates for existing code — so on an
existing repo, *propose the flag, do not silently add it*, and never add a flag the installed
TypeScript does not have.

## First: read the real config

```bash
npx tsc -v                 # TS 6.0 changed five defaults; TS 7 removed 6.0's deprecations [1]
npx tsc --showConfig       # resolved config: extends chains, defaults, everything
```

Do not reason from the `tsconfig.json` you can see. `extends` hides most of it.

## Defaults that moved (TS 6.0) [1]

| Option | Before 6.0 | 6.0 default |
|---|---|---|
| `strict` | `false` | **`true`** |
| `module` | `commonjs` | **`esnext`** |
| `target` | `es3`/`es5` | **floating, currently `es2025`** |
| `types` | every package in `node_modules/@types` | **`[]`** (list what you need) |
| `rootDir` | inferred from inputs | **the tsconfig's directory** |
| `noUncheckedSideEffectImports` | `false` | **`true`** |
| `libReplacement` | `true` | **`false`** |

Consequence for a repo moved across the boundary: missing `process`/`fs` globals mean
`"types": ["node"]`, and `dist/src/index.js` instead of `dist/index.js` means `"rootDir": "./src"`.

## Removed in TS 7 (deprecated in 6.0) [1]

`target: es5` · `--downlevelIteration` · `--moduleResolution node` (node10) and `classic` ·
`module: amd | umd | systemjs` · `--baseUrl` · `--esModuleInterop false` ·
`--allowSyntheticDefaultImports false` · `--alwaysStrict false` · `outFile` · namespace `module`
syntax · `asserts` on imports · `no-default-lib` directives · legacy `--jsx` factory flags.

New code may not rely on any of them, no matter how much of the internet still recommends `es5` plus
`--downlevelIteration`.

## The strict family

Turn on by default in new code; propose, with the cost stated, in old code.

| Flag | Catches | Cost |
|---|---|---|
| `strict` | the whole family below minus the ones marked otherwise | the base; non-negotiable in new code [1] |
| `noUncheckedIndexedAccess` | `arr[0]` and `record[key]` are possibly `undefined` | noisy in loops over known-length arrays; the single most valuable flag after `strict` [5] |
| `exactOptionalPropertyTypes` | `{ a?: string }` no longer accepts `{ a: undefined }` | strictest base has it on [5], the popular baseline omits it [5]; real friction with third-party types — greenfield libraries only |
| `noImplicitOverride` | a method silently stops overriding | free; always on [5] |
| `noFallthroughCasesInSwitch` | a `case` that falls into the next | free; always on [5] |
| `noPropertyAccessFromIndexSignature` | `obj.foo` where `foo` is an index signature | mild; makes `obj["foo"]` explicit [5] |
| `noImplicitReturns` | a code path that returns nothing | mild; catches missing `return` [5] |
| `noUnusedLocals` / `noUnusedParameters` | dead bindings | overlaps the linter; pick one owner, not both |
| `noUncheckedSideEffectImports` | a typo'd `import "./missing.css"` | default on in 6.0 anyway [1] |
| `verbatimModuleSyntax` | type imports surviving into runtime output | requires `import type` discipline; non-negotiable for libraries [1] |
| `erasableSyntaxOnly` | `enum`, `namespace`, parameter properties, `import =` | bans constructs people miss; required for `node --strip-types` [1] |
| `isolatedModules` | module-level hazards for single-file transpilers | free — most bundlers already need it [5] |
| `skipLibCheck` | (turns checking *off* for `.d.ts`) | pragmatic default: `true`, because `@types` conflicts are not yours to fix; know that you trade away `.d.ts` checking [5] |
| `moduleDetection: "force"` | files accidentally treated as global scripts | free [5] |

`noUncheckedIndexedAccess` is the flag most often switched off "for now". If you switch it off, say
so in the PR description — it is a decision, not a default.

## Three presets

**App, bundled** (Vite, Next, Rspack):

```json
{
  "compilerOptions": {
    "target": "esnext",
    "lib": ["esnext", "dom", "dom.iterable"],
    "module": "preserve",
    "moduleResolution": "bundler",
    "moduleDetection": "force",
    "jsx": "react-jsx",
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "noImplicitOverride": true,
    "noFallthroughCasesInSwitch": true,
    "verbatimModuleSyntax": true,
    "isolatedModules": true,
    "skipLibCheck": true,
    "noEmit": true,
    "types": []
  }
}
```

**Library, published** — the app preset plus the emit contract:

```json
{
  "compilerOptions": {
    "module": "nodenext",
    "moduleResolution": "nodenext",
    "declaration": true,
    "declarationMap": true,
    "sourceMap": true,
    "outDir": "dist",
    "rootDir": "./src",
    "composite": true,
    "verbatimModuleSyntax": true
  }
}
```

Add `"isolatedDeclarations": true` when you want declaration emit to be per-file and parallel (TS 5.5)
[1] — it forces explicit return types on everything exported, which is exactly the discipline a
published library needs anyway. [2]

**One-off script** — smallest thing that runs:

```json
{
  "compilerOptions": {
    "target": "esnext",
    "module": "nodenext",
    "strict": true,
    "erasableSyntaxOnly": true,
    "noEmit": true,
    "types": ["node"]
  }
}
```

`erasableSyntaxOnly` is what makes `node --strip-types file.ts` work: no `enum`, no `namespace` with
runtime code, no parameter properties, no `import =`/`export =`. [1]

## Migration order for an old repo

1. `npx tsc -v`, then `npx tsc --noEmit` — record the baseline error count. You need it later.
2. Move to TS 6.x first if you are below it; fix deprecations while they are still warnings, because
   7.0 removes them. [1]
3. Add `"types"`, `"rootDir"` explicitly — 6.0's defaults will otherwise surprise the build output.
4. `isolatedModules`, `verbatimModuleSyntax`, then `import type` fixes.
5. `noImplicitOverride`, `noFallthroughCasesInSwitch`, `noUncheckedIndexedAccess` — in that order,
   one commit each, error count in the message.
6. `exactOptionalPropertyTypes` last, and only if the repo can afford it.

Stop before step 6 unless asked. Each step is a reviewable commit; step 6 is usually a refactor.

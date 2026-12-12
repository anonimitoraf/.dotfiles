# modules — imports, exports, and what ships

Module syntax is where "types are erased" stops being free: a type imported as a value keeps a runtime
`import`, a `require` in an ESM file breaks the bundle, and `enum` survives into output that some
runtimes refuse to load. Get this layer wrong and no amount of type safety compensates.

## Import types as types

```ts ignore
// types.ts
export interface User { id: string }
export const DEFAULT_USER: User = { id: "0" };
```

```ts ignore
// consumer.ts — with verbatimModuleSyntax
import { User, DEFAULT_USER } from "./types.js";          // ✗ User is a type; verbatim keeps the import
import type { User } from "./types.js";                   // ✓ erased
import { DEFAULT_USER, type User } from "./types.js";     // ✓ inline form, one statement
```

`verbatimModuleSyntax` (TS 5.0) makes the distinction visible instead of guessing: what you write is
what emits. [1] It is mandatory for published libraries and strongly recommended everywhere else,
because guessing breaks the day a build tool stops using the TypeScript compiler. Enforced by Biome
`useImportType` (recommended) [4].

Same on the way out — `export type` for type-only exports, so a consumer's bundler can drop them.

## No `enum`

```ts wrong
export enum Direction { Up, Down }
```

An `enum` is TypeScript syntax with runtime output, so it cannot be erased — and both
`node --strip-types` and `--erasableSyntaxOnly` reject it outright. [1] It also has the confusing
const-vs-runtime double life and is the reason `noUnsafeEnumAssignment` exists in typescript-eslint. [8]

```ts right
export const DIRECTION = {
  Up: "up",
  Down: "down",
} as const;
export type Direction = (typeof DIRECTION)[keyof typeof DIRECTION]; // "up" | "down"
```

You get the literal union, the runtime object for iteration, no reverse mapping, and JSON that reads
like the wire format. Biome `noEnum` (stable, opt-in) [4].

## No `namespace`, no parameter properties

```ts wrong
export namespace Shapes { export const unit = 1 }
```

```ts wrong
export class Point {
  constructor(public x: number, public y: number) {}
}
```

Both are TypeScript-only constructs with runtime meaning, both rejected by `erasableSyntaxOnly`, and
both have plain replacements. [1]

```ts right
export class Point {
  readonly x: number;
  readonly y: number;
  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}
```

Biome `noNamespace`, `noParameterProperties` (stable, opt-in) [4].

## ESM, CJS, and extensions

| Situation | Correct import specifier |
|---|---|
| `module: nodenext`, ESM (`"type": "module"`) | `./util.js` — real extension, `.js` even though the file is `.ts` [1] |
| `module: nodenext`, CJS | `./util.js` as well; `require` only through `import =` (and `import =` is banned if `erasableSyntaxOnly` is on) |
| `moduleResolution: bundler` | `./util` — the bundler resolves extensions |
| package subpath | respect the package's `exports`; a subpath not listed there does not exist |

Mixing the two worlds is the number one cause of "works in tests, fails in prod": a CJS `require` in
an ESM graph, or a default import against a `module.exports =` object with `esModuleInterop` quietly
inventing one. If a repo is ESM, do not add a CJS file "just for the CLI".

## Publishing: the surface is `package.json`, not the folder

```json
{
  "name": "mylib",
  "type": "module",
  "exports": {
    ".": {
      "types": "./dist/index.d.ts",
      "import": "./dist/index.js",
      "require": "./dist/index.cjs"
    },
    "./package.json": "./package.json"
  },
  "types": "./dist/index.d.ts",
  "files": ["dist"]
}
```

`types` must come first inside each `exports` entry, or a `node16`/`nodenext` consumer resolves the
JS and types separately and gets a false mismatch. `files` decides what is published; without it,
`src/`, tests, and sourcemaps-for-someone-else's-debugger ship too.

Declaration emit has its own discipline:

| Option | Effect |
|---|---|
| `declaration: true` | emit `.d.ts` (required for any published package) |
| `declarationMap: true` | "go to definition" lands on source, not on the `.d.ts` |
| `isolatedDeclarations: true` (TS 5.5) | every declaration must be inferable from its own file, so emit is per-file and parallel; forces explicit return types on exports [1] |
| `composite: true` | required in a referenced project; implies `declaration` |

`isolatedDeclarations` is the option that makes a monorepo's type build fast *and* makes the public
API reviewable, because every exported signature is written down. It is also the one that will fail
loudly on a hundred files the first time — offer it for greenfield packages, not as a surprise PR.

## `import type` discipline pays off in three places

1. Type-only files (`types.ts`, `*.d.ts`) never end up in the runtime graph.
2. Bundlers stop shipping modules that only provided a type — the classic "why is lodash in my bundle".
3. Circular imports that only existed because of a type stop existing.

## Escape clause

- Generated declaration files and vendored `.d.ts` keep their own import style; do not reformat them.
- A dual-publish package may need `export =`/`import =` in a hand-written CJS entry — quarantine it
  in one file, and do not enable `erasableSyntaxOnly` in that project until it is gone.

## Version note

`verbatimModuleSyntax`: TS 5.0 (replaces `importsNotUsedAsValues`/`preserveValueImports`, both
removed). `isolatedDeclarations`: TS 5.5. `rewriteRelativeImportExtensions`: TS 5.7.
`erasableSyntaxOnly`: TS 5.8. TS 6.0 deprecated `moduleResolution: node`/`classic`, `--baseUrl`,
`outFile`, and the `amd`/`umd`/`systemjs` module kinds; TS 7 removes them, so a legacy build config is
a migration, not an option. [1]

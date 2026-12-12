# typescript — what Node will actually run

Node is not a TypeScript compiler. It **erases** types, character for character, and runs the result.
Stable since 24.12.0 / 25.2.0, on by default since 22.18.0 / 23.6.0. [2]

Two consequences decide everything in this file:

1. Anything that needs a *transform* (not an erasure) is rejected at load time.
2. `tsconfig.json` is ignored. `paths`, downleveling and `jsx` do not exist at runtime. [2]

`tsc` still does the type checking; Node only runs the output. The type-layer rules (strictness,
`any`/`as` bans, complexity budget) are in the `pragmatic-typescript` skill.

## The four things that throw

```ts wrong min=22
enum Direction { Up, Down }
console.log(Direction.Up);
```

`ERR_UNSUPPORTED_TYPESCRIPT_SYNTAX`: enums have runtime semantics, so erasing them changes behaviour.
`--experimental-transform-types` used to cover this and was **removed in Node 26**. [2]

```ts wrong min=22
namespace Runtime {
  export const x = 1;
}
console.log(Runtime.x);
```

Namespaces that contain **only types** are fine — they erase. Namespaces with runtime code are not. [2]

```ts wrong min=22
class Point {
  constructor(public x: number, public y: number) {}
}
console.log(new Point(1, 2).x);
```

Parameter properties create assignments; they are not erasable. Write the fields out.

```ts wrong min=22
import fs = require("node:fs");
console.log(typeof fs.readFileSync);
```

`import x = require()` is CJS syntax with runtime meaning. Use `import fs from "node:fs"` (ESM) or
`createRequire` (CJS interop).

## The replacements

```ts right min=22
const DIRECTION = { Up: "up", Down: "down" } as const;
type Direction = (typeof DIRECTION)[keyof typeof DIRECTION];

export function parse(raw: string): Direction {
  if (raw !== "up" && raw !== "down") throw new Error(`bad direction: ${raw}`);
  return raw;
}

console.log(parse(DIRECTION.Up));
```

```ts right min=22
// type-only namespace: erases cleanly
namespace Types {
  export type Id = string;
}
const id: Types.Id = "abc";
console.log(id);
```

```ts right min=22
class Point {
  readonly x: number;
  readonly y: number;
  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}
console.log(new Point(1, 2).x);
```

## Specifiers carry real extensions

```ts
import { helper } from "./helper.ts"; // not "./helper"
```

Node does not guess. `.ts` in the specifier, `.mts` to force ESM, `.cts` to force CJS — and `.tsx` is
not supported at all. [2]

Enabling `allowImportingTsExtensions` in `tsconfig.json` lets `tsc` accept those specifiers; it
requires `noEmit` (or `emitDeclarationOnly`), which is exactly the setup where Node does the emitting. [2]

## Type imports need the keyword

```ts
import type { User } from "./types.ts";      // erased
import { type User, load } from "./types.ts"; // inline form
import { User } from "./types.ts";            // runtime import of a type → error at run time
```

Without `type`, Node keeps the import because it cannot know it was a type. `verbatimModuleSyntax`
makes the compiler agree with the runtime. [2]

## A tsconfig that matches the runtime

```json
{
  "compilerOptions": {
    "target": "esnext",
    "module": "nodenext",
    "moduleResolution": "nodenext",
    "rewriteRelativeImportExtensions": true,
    "erasableSyntaxOnly": true,
    "verbatimModuleSyntax": true,
    "allowImportingTsExtensions": true,
    "noEmit": true,
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "types": ["node"]
  }
}
```

`rewriteRelativeImportExtensions` (TS 5.7) lets you write `./x.ts` in source and have `tsc` emit
`./x.js` when you *do* build. `erasableSyntaxOnly` (TS 5.8) is the compiler-side twin of Node's
rule — it errors on exactly the four constructs above. [2]

A `noEmit` setup with Node running the source is the simplest correct configuration. Build to `.js`
only when you need to ship to a Node older than your source's syntax, or to a registry.

## ES modules only, or a shim

`.ts` files follow the same module-system rules as `.js`: `"type": "module"` in the nearest
`package.json` for ESM, extensions `.mts`/`.cts` when you want it forced. [2]

If a CJS file must load a `.ts` file, `createRequire` works, but reach for it only in a migration:

```js right
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
console.log(typeof require);
```

## Escape clause

- A build step (tsc, tsup, esbuild) legitimately removes every constraint in this file — including
  `enum` support. If the repo builds before it runs, this reference is about `tsc`'s output, not about
  erasability.
- `tsx` and `ts-node` handle enums, `paths` and decorators. Using one is a decision with a dependency
  cost, not a mistake — but pick one and write it down.
- Test files may use whatever the test runner supports.

## Version note

Type stripping: on by default 22.18.0/23.6.0, no experimental warning 22.18.0/24.3.0, **stable
24.12.0/25.2.0**. `--experimental-transform-types`: added 22.7.0, **removed 26.0.0**.
`erasableSyntaxOnly`: TS 5.8. `rewriteRelativeImportExtensions`: TS 5.7. [1][2]

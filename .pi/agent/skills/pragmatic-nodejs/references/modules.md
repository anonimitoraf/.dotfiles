# modules — ESM, CJS, and what a specifier means

Node will not convert between module systems. `.mjs`/`.mts` are always ESM, `.cjs`/`.cts` are always
CJS, and `.js`/`.ts` follow the nearest `package.json` `"type"`. [2] Everything else in this file
follows from that.

## Detect before you write

```bash
node -p "require('./package.json').type ?? 'commonjs (default)'"
node --input-type=module -e 'console.log(typeof import.meta.dirname)'   # ESM-only globals work?
```

## The shape of a correct ESM file

```js right
import path from "node:path";

const here = import.meta.dirname;   // absolute directory of this file
const file = import.meta.filename;  // absolute path of this file
console.log(path.isAbsolute(here) && path.isAbsolute(file));
```

- `node:` prefix on every builtin: unambiguous, and impossible to shadow with a package named `fs`.
  [6]
- `import.meta.dirname` / `import.meta.filename` replace `__dirname`/`__filename`, which do not exist
  in ESM. `import.meta.main` replaces `require.main === module`. [2]
- top-level `await` is legal in ESM — and note that `require(esm)` only supports modules *without* it.
  [2]

```js wrong
// CJS habits in an ESM file
console.log(typeof import.meta.url);
console.log(__dirname);
```

That throws `ReferenceError: __dirname is not defined in ES module scope`. It fails loudly — the
dangerous version is a `typeof __dirname` guard that silently falls back to `process.cwd()` and then
serves files from the wrong directory.

## Extensions are mandatory, and `exports` is the API

In ESM, `import './util'` does not resolve — Node does not append `.js` or probe directories. Write
`./util.js`. [2] Directory imports (`./lib/`) need an `index.js` inside and an explicit specifier.

A published package's real API is its `exports` map, not its file tree:

```json
{
  "name": "mylib",
  "type": "module",
  "exports": {
    ".": { "types": "./dist/index.d.ts", "import": "./dist/index.js", "require": "./dist/index.cjs" },
    "./package.json": "./package.json"
  },
  "files": ["dist"]
}
```

Conditions are matched in order: put `types` first, then the runtime conditions. Anything not listed in
`exports` is **not importable** — including files that exist on disk. That is the feature. [6]

## CJS is not dead, but do not mix it casually

| You are in | You want | Use |
|---|---|---|
| ESM | a CJS dependency | `import x from 'cjs-pkg'` — default import gets `module.exports` [2] |
| CJS | an ESM dependency **without top-level await** | `require('esm-pkg')` works on modern Node [2] |
| CJS | an ESM dependency **with top-level await** | `await import('esm-pkg')` inside an async function |
| either | a path relative to the current file | `new URL('./x', import.meta.url)` (ESM), `path.join(__dirname, 'x')` (CJS) |

```cjs right
// authored as .cjs: __dirname exists here, and this is what the CJS side of a package looks like
const path = require("node:path");
console.log(typeof __dirname === "string" && path.isAbsolute(__dirname));
```

Do not create a `.cjs` file inside an ESM package "just for the CLI". Either make the CLI ESM or split
the package; a mixed tree is where `ERR_REQUIRE_ESM` and "works in tests, fails in prod" come from.

## Dual publishing, if you must

Requirements, in order of how often they are forgotten:

1. Two builds (ESM + CJS) from the same source, or one ESM build and a CJS wrapper.
2. `exports` with `import` and `require` conditions, `types` first, and a
   `package.json` subpath export (some tools read it). [6]
3. The ESM build must be `.mjs` or live under `"type": "module"`; the CJS build `.cjs` or under
   `"type": "commonjs"`.
4. No top-level `await` in the ESM entry if CJS consumers need `require()` to work. [2]
5. Test both: `node --input-type=module -e "import('mylib')"` and
   `node --input-type=commonjs -e "require('mylib')"`.

If only one format is needed, ship ESM and be done.

## ESM globals you should stop hand-rolling

| Need | Use | Instead of |
|---|---|---|
| resolve a sibling path | `import.meta.dirname` | `path.dirname(fileURLToPath(import.meta.url))` |
| read a file next to the module | `new URL('./data.json', import.meta.url)` | string-concatenated `__dirname` |
| detect "am I the entrypoint" | `import.meta.main` | `require.main === module` |
| JSON import | `import data from './x.json' with { type: 'json' }` | `readFile` + `JSON.parse` for static data |

## Escape clause

- Bundled code (workers, serverless handlers, Vite/Rollup output) has no `node_modules` and no
  package.json; module rules there are the bundler's, not Node's.
- A single-file script may be CJS by extension (`.cjs`) if the repo's toolchain is CJS — consistency
  beats purity.
- Generated dual-publish output is exempt; regenerate instead of editing.

## Version note

`import.meta.dirname`/`filename`: Node 20.11/21.2. `import.meta.main`: recent Node (check with
`node -p`). `require(esm)` for modules without top-level await: flag-free in current LTS lines. [1][2]

# tooling-ci — make the rules run without you

A rule that lives only in a skill is a suggestion. Two config files and one CI job turn it into a
gate. Do not build more than this until the project has a reason.

## Division of labour (repeat it until it stops being confused)

| Job | Tool | Never |
|---|---|---|
| type errors, narrowing, `.d.ts` emit | `tsc --noEmit` (or `tsc` for a library) | a linter cannot type-check; Biome's inference is partial and `nursery` [4] |
| syntax, style, imports, `any`, `!`, `@ts-ignore`, `enum` | Biome stable rules | Biome's typed rules as a substitute for `tsc` |
| promises, explicit return types | Biome `types` domain — experimental [4] | enabling it silently: it turns on the scanner and slows lint |
| tests + type-level tests | Vitest (`typecheck`) | jest + ts-jest in a new project |

## `biome.json` for a new project

```jsonc
{
  "$schema": "https://biomejs.dev/schemas/2.6.10/schema.json",
  "files": { "includes": ["**", "!**/dist", "!**/coverage", "!**/*.d.ts"] },
  "formatter": { "enabled": true, "indentStyle": "space", "lineWidth": 100 },
  "linter": {
    "enabled": true,
    "rules": {
      "recommended": true,
      // bans that are opt-in in Biome; all stable
      "suspicious": { "noExplicitAny": "error", "noTsIgnore": "error" },
      "style": {
        "noEnum": "error",
        "noNamespace": "error",
        "noParameterProperties": "error",
        "useConsistentTypeDefinitions": { "level": "error", "options": { "style": "interface" } }
      }
    },
    // "types" is nursery-grade; leave it off until the project can afford the scanner
    "domains": { "types": "none" }
  },
  "assist": { "actions": { "source": { "organizeImports": "on" } } }
}
```

Rules to leave alone until you have a reason: `noRestrictedTypes` (only worth it once you have a house
style to enforce), `useExplicitType` (`nursery`, and return-type discipline is a review concern, see
`inference.md`), and anything in `nursery`.

`biome check` in development (`--write` to fix), `biome ci` in CI (no writes, non-zero on any
diagnostic). Check `npx @biomejs/biome --version` before trusting any rule id in this file — rule
groups move. [4]

## `tsconfig.json`

Full presets in `tsconfig.md`. The only non-negotiable for CI is that something runs `tsc --noEmit`
on the whole project, not just the editor's open files.

## Vitest, including type-level tests

```ts ignore
// vitest.config.ts
import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    typecheck: { enabled: true, include: ["**/*.test-d.ts"] },
  },
});
```

```ts ignore
// result.test-d.ts — compiled, never executed
import { expectTypeOf } from "vitest";
import { divide } from "../src/divide.js";

expectTypeOf(divide(1, 2)).toEqualTypeOf<{ ok: true; value: number } | { ok: false; error: "div-by-zero" }>();
```

This is the only honest way to test a type-level contract: a type that silently widens still passes
runtime tests. Use it for branded parsers, discriminated unions, and any published generic.

## CI: three jobs, in this order

```yaml
- run: npm ci
- run: npx tsc --noEmit          # types first: fastest signal, and a lint pass on broken types lies
- run: npx @biomejs/biome ci     # lint + format, read-only
- run: npx vitest run --typecheck
```

Order matters: type errors change what the linter sees, and lint output drowns out the one error that
actually broke the build.

## The TypeScript version gate

Before any major TypeScript bump, run:

```bash
npm view typescript-eslint peerDependencies
```

typescript-eslint 8.75.0 (latest, including canary) declares `typescript >=4.8.4 <6.1.0`. [6] So:

| Repo lints with | TS 7 is |
|---|---|
| Biome | free — Biome parses TS itself and needs no `typescript` package [4] |
| typescript-eslint | **blocked** for typed rules until the peer range widens |
| ESLint, syntax-only | free |

Never propose a TypeScript upgrade as a fix for a type error, and never let `npm install typescript@latest`
land quietly in a typescript-eslint repo — the failure mode is losing half the lint suite without any
error message saying so.

## Migrating an existing repo (only when asked)

1. Run `scripts/audit.sh .` and paste the numbers into the PR description. Numbers beat adjectives.
2. Decide: keep the existing linter, or adopt Biome *for the whole repo* in one commit. Mixed linters
   in one repo means two sources of truth and two suppressions to maintain.
3. If Biome replicates ESLint rules, keep the Behaviour identical first (`recommended: true`), then
   promote the opt-in bans one commit at a time so each has a reviewable diff.
4. Delete the old config in the same commit as the new one lands. Two configs is worse than either.

## Escape clause

- A repo with an established ESLint + typescript-eslint setup does not need this file's opinion. Use
  what is there (`environment.md`).
- Monorepos with per-package toolchains: root config runs the whole tree, nested `biome.jsonc` files
  must set `"root": false` and inherit with `extends`. [4]
- If Biome reports a parse error on code the TypeScript compiler accepts, that is a parser gap, not a
  type error — pin the Biome version and report it rather than rewriting working code.

## Version note

Biome 2.x added multi-file analysis, its own type inference, and `linter.domains` (the `types` domain
holds the type-aware rules). Rule ids used above were checked against the 2.6.10 configuration schema.
`biome ci` is the no-write CI command in 2.x. [4]

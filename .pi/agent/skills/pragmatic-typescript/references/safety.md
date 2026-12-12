# safety — the escalation ladder

A type error is information. Every step that silences it without answering it is a debt with a
runtime failure attached. Climb in this order and stop at the first rung that actually holds.

| Rung | Move | Never |
|---|---|---|
| 1 | model the type correctly | — |
| 2 | narrow (`typeof`, `in`, `instanceof`, discriminant) | `!` |
| 3 | `unknown` + parse at the boundary | `any` |
| 4 | type predicate / assertion function, written once | `as` sprinkled at call sites |
| 5 | one `as`, with a comment naming the invariant that makes it safe | bare `as` |
| 6 | `@ts-expect-error` with a reason and an exit condition | `@ts-ignore` |

## `any` — banned

`any` disables checking *and* spreads silently: every value it touches becomes `any` too. The handbook
calls it "please turn off type checking for this thing … similar to putting an `@ts-ignore` comment
around every usage of the variable"; Google notes it "can mask severe programming errors". [3][2]

The compiler will not stop you:

```ts anti
type User = { id: string; name: string };
declare function readBody(): unknown;

export function shout(): string {
  const body: any = readBody();
  return body.name.toUpperCase(); // compiles; the argument becomes a runtime TypeError
}
```

Parse instead — one predicate, reused:

```ts right
interface User { id: string; name: string }
declare function readBody(): unknown;

function isUser(value: unknown): value is User {
  return typeof value === "object" && value !== null &&
    "id" in value && typeof value.id === "string" &&
    "name" in value && typeof value.name === "string";
}

export function shout(): string {
  const body = readBody();
  if (!isUser(body)) throw new Error("invalid user payload");
  return body.name.toUpperCase();
}
```

Enforcement: Biome `noExplicitAny` (recommended) [4]; typescript-eslint `no-explicit-any` plus
`no-unsafe-*` (strict-type-checked) [6].

## `as` — banned except two cases

`as` asserts, it does not check. A wrong assertion compiles, survives refactors of the source type,
and fails at runtime — while the type system reports full coverage.
```ts anti
type User = { id: string; name: string };
declare function readBody(): unknown;

export function parseUser(): User {
  return readBody() as User; // no validation happened; the annotation is a claim
}
```

The two sanctioned uses — `as const` (see `inference.md`) and one assertion at a validated boundary:

```ts right
// one assertion at a validated boundary, with the invariant named
export function parseUser(raw: unknown): { id: string; name: string } {
  if (typeof raw !== "object" || raw === null || !("id" in raw) || !("name" in raw)) {
    throw new Error("invalid user payload");
  }
  if (typeof raw.id !== "string" || typeof raw.name !== "string") {
    throw new Error("invalid user payload");
  }
  return raw as { id: string; name: string }; // safe: every field checked above
}
```

Enforcement: typescript-eslint `no-unnecessary-type-assertion`, `prefer-as-const` [6]. Biome has no
equivalent — this one is review discipline.
## `!` — banned

Non-null assertion tells the compiler "trust me" about absence, which is exactly the case that has a
runtime failure. It also silently produces `NaN`-shaped bugs when the value is present but wrong.

```ts anti
const cache = new Map<string, number>();

export function bump(key: string): number {
  const current = cache.get(key);
  cache.set(key, current! + 1); // absent key → NaN, no error anywhere
  return cache.get(key)!;
}
```

```ts right
const cache = new Map<string, number>();

export function bump(key: string): number {
  const next = (cache.get(key) ?? 0) + 1;
  cache.set(key, next);
  return next;
}
```

Enforcement: Biome `noNonNullAssertion` (recommended) [4]; typescript-eslint `no-non-null-assertion`
[6].

## `@ts-ignore` → `@ts-expect-error`

`@ts-ignore` is invisible to the future: when the underlying error goes away, nothing tells you, and
the suppression outlives its reason. `@ts-expect-error` fails loudly the day it becomes unnecessary.

```ts wrong
const count = "3";
export const total: number = count; // this is the real error
```

```ts anti
const count = "3";
// @ts-ignore - someone else's problem
export const total: number = count; // suppression hides the error above; that is the whole trick
```

```ts right
const count = "3";
export const total: number = Number.parseInt(count, 10);
```

When suppression is genuinely correct (a broken third-party `.d.ts`, a deliberate negative test),
the comment carries three things: why, a reference, and when to remove it.

```ts anti
declare const thirdParty: { signal?: AbortSignal };
// @ts-expect-error: upstream d.ts marks `signal` optional although the runtime always sets it;
// remove after upgrading past v3 (issue #123)
export const required: { signal: AbortSignal } = thirdParty;
```

`@ts-expect-error` with no reason is the same debt as `@ts-ignore`; both are `ban-ts-comment` [6] and
`noTsIgnore` [4] violations once their reason rots.

## Assertion functions — one check, many call sites

A predicate is a runtime check. An `asserts` function is a runtime check *that narrows for the rest of
the scope*, which is what people actually reach for `!` to get.

```ts right
export function assertDefined<T>(value: T | undefined, label: string): asserts value is T {
  if (value === undefined) throw new Error(`expected ${label} to be defined`);
}

declare const rawPort: string | undefined; // e.g. process.env.PORT
assertDefined(rawPort, "PORT");
export const port = Number.parseInt(rawPort, 10); // narrowed, no `!`
```

An `asserts` function is a promise to every caller: keep it short, and never annotate `asserts x is T`
when it only checks truthiness.
## `unknown` in `catch`

With `strict` (and `useUnknownInCatchVariables`), a caught value is `unknown`. That is correct and
should stay that way — typing it `any` re-opens the hole the whole file is about.

```ts right
export function describe(err: unknown): string {
  if (err instanceof Error) return err.message;
  if (typeof err === "string") return err;
  return "unexpected error";
}
```

Enforcement: typescript-eslint `use-unknown-in-catch-callback-variable`, `only-throw-error` [6].

## Escape clause

- Generated code and vendored `.d.ts`: exempt from every rule here; do not edit them, and do not let
  their types leak into your signatures unexamined.
- A JS→TS migration shim may use `any` *with a tracking issue* and a file-level `// TODO(ts-migration)`,
  as the handbook itself allows for in-progress migrations. [3]
- Negative type tests (`expectTypeOf`, `@ts-expect-error`) exist to produce errors: correct by design.

## Version note

`unknown` as the `catch` variable type: TS 4.4. `in`-narrowing of `unknown`: TS 4.9. `as const`: TS
3.4. Nothing here changed in 6.0 or 7.0. [1]

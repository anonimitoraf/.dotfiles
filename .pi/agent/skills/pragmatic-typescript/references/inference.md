# inference — annotate boundaries, not everything

TypeScript's inference is the feature. An annotation that repeats what the compiler already knows is
noise that later drifts out of sync. Google's guidance is precise: rely on inference "for all type
expressions (variables, fields, return types, etc), **except where a module's exported API needs
explicit type annotations**". [2]

| Where | Annotate? | Why |
|---|---|---|
| exported function return | **yes** | it is the contract; otherwise a change deep inside silently changes your API [2] |
| exported constant / class field | **yes** | same contract, read by other modules |
| function parameters | **yes** | inference cannot see call sites |
| local `const`/`let` with an initializer | no | the initializer already said it |
| local arrow callback | no | contextual typing gives it to you [2] |
| export whose type is a literal union | no — use `as const` + derive | keeps the narrow type [1] |
| anything inference gives you `any` for (`new Map()`, `[]`) | **yes** | inference has nothing to work with |

## Redundant annotations

```ts anti
let count: number = 0;
const label: string = "inbox";
const flags: Set<string> = new Set<string>();
export function double(n: number): number { return n * 2; } // this one is correct: it is exported
```

```ts right
let count = 0;
const label = "inbox";
const flags = new Set<string>();

export function double(n: number): number { return n * 2; }
```

Specifying the generic twice (`const s: Set<string> = new Set<string>()`) is the same mistake one
level down. [2]

## Annotate where inference has nothing

```ts anti
const cache = new Map();        // Map<any, any> — every get() is `any` from here on
const handlers = [];            // widens as you push; the element type is guesswork
```

```ts right
const cache = new Map<string, number>();
const handlers: Array<(event: string) => void> = [];
```

## Annotate for readability, not for the compiler

Google's exception is worth keeping: a long chain can be undebuggable without a hint. [2]

```ts right
declare function getSomeValue(): { transform(): { amount: number } };

export async function total(): Promise<number> {
  // the annotation documents the shape; the chain is otherwise hard to read
  const amount: number = await Promise.resolve(getSomeValue()).then((r) => r.transform().amount);
  return amount;
}
```

The annotation is documentation; the compiler would have found the type anyway. This is the only
sanctioned reason for a redundant local annotation — and it is rare.

## `: T` vs `satisfies` vs `as`

Three tools, three different jobs. `as` is banned except `as const` and one documented boundary
assertion (`safety.md`); `satisfies` is the one people forget.

```ts anti
interface Route { path: string; auth: boolean }

const routes = {
  home: { path: "/", auth: false },
  inbox: { path: "/inbox", auth: true },
} as Record<string, Route>;

// `as` discarded the literal keys: every name below is unchecked, and a typo falls back silently
export function pathFor(name: string): string {
  return routes[name]?.path ?? "/";
}

export const same: string = pathFor("hme"); // compiles: the typo is not a type error
```

```ts right min=4.9
interface Route { path: string; auth: boolean }

const routes = {
  home: { path: "/", auth: false },
  inbox: { path: "/inbox", auth: true },
} satisfies Record<string, Route>;

export const homePath: string = routes.home.path;
export type RouteName = keyof typeof routes; // "home" | "inbox" — preserved
```

| Form | Checks the value | Keeps the narrow type |
|---|---|---|
| `const x: T = value` | yes | no — widens to `T` |
| `const x = value satisfies T` | yes | yes |
| `const x = value as T` | **no** | asserts `T`; the original type is discarded |
| `const x = value as const` | n/a | yes, and makes it deeply readonly |

`satisfies` is TS 4.9+; on older compilers, split the annotation from the value and accept the wider
type.

## `as const` and derived types

```ts right
export const STATUS = ["idle", "loading", "error"] as const;
export type Status = (typeof STATUS)[number]; // "idle" | "loading" | "error"

const handlers = {
  idle: () => "waiting",
  loading: () => "working",
  error: () => "failed",
} satisfies Record<Status, () => string>;
```

One source of truth, no `enum`, no duplicated union — and adding `STATUS` member makes the
`satisfies` fail until the handler exists. That is the whole point.

## Return types on callbacks

A callback whose result is ignored must not be typed `any`, and should be `void`:

```ts anti
declare function each(fn: () => any): void;
```

```ts right
declare function each(fn: () => void): void;
```

`void` stops the callee from using a return value that was never meant to exist; `any` lets them
`fn().doSomething()` on garbage. [3]

## Escape clause

- Generated types and vendored `.d.ts`: whatever they say wins; do not annotate around them.
- Migration shims may annotate aggressively while the JS side is still untyped — that is what
  annotations are for.
- Tests may annotate locals to pin an expected type. That is a type assertion in the useful sense.

## Version note

`satisfies`: TS 4.9. `as const`: TS 3.4. Constrained `infer`: TS 4.7/4.8. `verbatimModuleSyntax`
affects *import* form, not inference, but pairs with type-only annotations (see `modules.md`). [1]

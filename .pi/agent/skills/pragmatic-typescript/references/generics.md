# generics — earn the parameter

A generic is a way to relate two types to each other. If nothing is related, the parameter is
decoration, and decoration has a cost: every caller must reason about a variable that does nothing.

**The test:** a type parameter must appear at least twice in the signature, *and* at least one
appearance must be an input and one an output. Otherwise delete it. The handbook states the extreme
version of this rule outright — never have a generic type that does not use its type parameter. [3]

## Params that earn nothing

```ts anti
export function double<T extends number>(value: T): number {
  return value * 2; // T is unused in the result: it constrains nothing, and callers must still read it
}
```

```ts right
export function double(value: number): number {
  return value * 2;
}
```

```ts anti
export function first<T>(items: T[]): unknown {
  return items[0]; // T in, nothing out: delete T, use unknown
}
```

Enforcement: typescript-eslint `no-unnecessary-type-parameters` (strict-type-checked) [6]. Biome has
no equivalent, so this one is on review.

## Two parameters is the budget

`Map<K, V>` is two. `useMemo<T, D>` is two. A third usually means the caller wanted to pass an object:

```ts anti
export function createQuery<TData, TVars, TError>(config: {
  query: string;
  vars: TVars;
  onSuccess: (data: TData) => void;
  onError: (error: TError) => void;
}): void {
  void config;
}
```

```ts right
interface QueryConfig<TData, TVars> {
  query: string;
  vars: TVars;
  onSuccess: (data: TData) => void;
  onError: (error: unknown) => void;
}

export function createQuery<TData, TVars>(config: QueryConfig<TData, TVars>): void {
  void config;
}
```

Same expressiveness, and the config object now has a name that can be reused, documented, and
`extends`-ed. (`TError` also disappears, because a thrown value is `unknown` and pretending otherwise
is a lie — see `async-errors.md`.)

## `const` type parameters — keep the literals

Without `const`, an array literal widens to `string[]` and the literal types are gone. With it, the
inference is a readonly tuple. TS 5.0+. [1]

```ts wrong min=5.0
export function makeTuple<T extends readonly unknown[]>(items: T): T {
  return items;
}
export const tuple = makeTuple([1, "a"]);
export const first: 1 = tuple[0]; // widened: not 1
```

```ts right min=5.0
export function makeTuple<const T extends readonly unknown[]>(items: T): T {
  return items;
}
export const tuple = makeTuple([1, "a"]); // readonly [1, "a"]
export const first: 1 = tuple[0];
```

The usual win is config tables and route lists: one `const` parameter replaces an `as const` at every
call site.

## Defaults are for the caller, constraints are for the body

```ts right
export interface Column<T, K extends keyof T = keyof T> {
  field: K;
  render: (value: T[K]) => string;
}

declare const user: { id: string; age: number };
const byField: Column<typeof user, "age"> = { field: "age", render: (age) => String(age) };
```

A default that is *wider* than any practical call (`= unknown`) hides bugs; a constraint that is
wider than the body needs (`extends string`) adds noise. Match the constraint to what the body
actually does — nothing more.

## Overloads vs a union

A union parameter is the default. Overloads are for one case only: when the **return type** depends
on which input shape was passed in a way a union cannot express.

```ts anti
export function format(value: string): string;
export function format(value: number): string;
export function format(value: string | number): string {
  return String(value);
}
```

```ts right
export function format(value: string | number): string {
  return String(value);
}
```

```ts right min=4.7
export function parse(input: string): string;
export function parse(input: Uint8Array): string;
export function parse(input: string | Uint8Array): string {
  return typeof input === "string" ? input : new TextDecoder().decode(input);
}
```

If you keep overloads: most specific signature first, because the first match wins — a general
overload placed first makes later ones unreachable. [3] Merge signatures that differ only in trailing
optional parameters into one signature with optionals. [3] typescript-eslint `unified-signatures`
catches the mechanical cases. [6]

## Variance annotations are rarely worth it

`in`/`out` (TS 4.7) let you declare variance instead of letting the compiler infer it.

```ts right min=4.7
export interface Producer<out T> { get(): T }
export interface Consumer<in T> { accept(value: T): void }
```

Reach for them only when the compiler infers the wrong variance (it cannot for structurally recursive
types) or when you want the error message to be explicit in a published API. Otherwise they are a
comment that can be wrong.

## Two patterns worth naming

| Pattern | Shape |
|---|---|
| pass-through wrapper | `function tap<T>(value: T, fn: (v: T) => void): T` — `T` in and out, legitimate |
| constrained key access | `function get<T, K extends keyof T>(obj: T, key: K): T[K] { return obj[key]; }` — two params, both used, both informative |

## Escape clause

- A published utility type (`Result<T, E>`, `Brand<T, B>`, a typed router) may be more complex than
  the budget allows, because the complexity *is* the product — but then it needs type-level tests.
- Framework adapters (`useState<T>`, `forwardRef`) mirror someone else's generic API; match it rather
  than re-deriving it.

## Version note

`const` type parameters: TS 5.0. `NoInfer<T>`: TS 5.4. Variance annotations: TS 4.7. `satisfies` as a
generic-inference aid: TS 4.9. Nothing here changed in 6.0/7.0. [1]

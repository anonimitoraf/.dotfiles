# complexity — the type budget

Type-level cleverness has a cost that is paid by every future reader and every future compiler
version. Google's style guide names both costs directly: mapped and conditional types "require the
reader to mentally evaluate the type expression", and their "evaluation model … is underspecified,
not always well understood, and often subject to change in TypeScript compiler versions", so code can
"accidentally" compile. [2]

So a type must earn its complexity. When it does not, write the boring type out — a wrong-looking
boring type is easier to review than a clever correct one.

## The budget

| Rule | Limit | Rationale |
|---|---|---|
| conditional / mapped / `infer` nesting | ≤ 2 levels | past two, the reader is simulating a program [2] |
| `infer` clauses per type | ≤ 2 | each one is a hidden existential |
| `extends ? :` branches | ≤ 3 | else a named union or overloads |
| public type definition | ≤ 20 lines | longer is a module, or three types wearing one name |
| generic parameters | ≤ 2 | more means the caller wants an object parameter [3] |
| `Omit<Pick<Partial<…>>>` composition | ≤ 2 deep | the type tells you nothing about the shape |
| single-use generic | forbidden | it adds a variable nobody reads |
| "explainable in one sentence" | required | if you cannot, the type is the problem |
| `Record<string, any>` as config or app state | forbidden | it models "I have not decided" |

The budget applies to **public** types as written, not to the expansion the compiler computes. A
20-line type whose expansion is 200 lines is a red flag on its own.

## Nesting: name the intermediates

```ts anti
type ApiResult<T> = T extends { data: infer D }
  ? D extends Array<infer I>
    ? { items: I[]; count: number }
    : D extends null
      ? { item: null }
      : { item: D }
  : never;
```

Three levels, three `infer`s, and the reader has to run the compiler in their head. Same meaning,
readable:

```ts right
interface Envelope<T> { data: T }
interface Collection<T> { items: T[]; count: number }
interface Single<T> { item: T }

type Payload<T> = T extends Envelope<infer D> ? D : never;
type ApiResult<T> = Payload<T> extends unknown[] ? Collection<Payload<T>[number]> : Single<Payload<T>>;
```

Two levels, one `infer` each, and each name says what it means. If `ApiResult` grows a third case,
that is the signal to stop computing types on `T` and accept a union at the boundary.

## Branch count: a union is three lines

```ts anti
type Label<T> = T extends string ? "text" : T extends number ? "numeric" : T extends boolean ? "flag" : T extends null ? "empty" : "other";
```

```ts right
type Label<T> = T extends string
  ? "text"
  : T extends number
    ? "numeric"
    : T extends boolean
      ? "flag"
      : "other";
```

Same type, and the second version is reviewable. Past three branches, invert it: ask the caller to
pass `"text" | "numeric" | "flag"` and delete the conditional.

## Composition: write the shape

```ts anti
type UserPatch = Partial<Pick<Omit<{ id: string; name: string; age: number }, "id">, "name" | "age">>;
```

The reader cannot see the result without the editor's hover. Say it:

```ts right
interface UserPatch { name?: string; age?: number }
```

If the shape must derive from a source of truth, derive it once and give the operator a name:

```ts right
interface User { id: string; name: string; age: number }
type Writable = "name" | "age";
type UserPatch = Partial<Pick<User, Writable>>;
```

## Single-use generics

A generic parameter that appears once in the signature is not a parameter; it is an unchecked cast
with extra steps.

```ts anti
export function parseJson<T>(raw: string): T {
  return JSON.parse(raw) as T; // the caller picks the type; nothing verifies it
}
```

```ts right
export function parseJson(raw: string): unknown {
  return JSON.parse(raw);
}

export function parseJsonAs<T>(raw: string, is: (value: unknown) => value is T): T {
  const value = JSON.parse(raw);
  if (!is(value)) throw new Error("invalid payload");
  return value;
}
```

Enforcement: typescript-eslint `no-unnecessary-type-parameters` (strict-type-checked) [6]. Biome has
no equivalent.

## `Record<string, any>` is a decision not to decide

```ts anti
export const config: Record<string, any> = {};
export function port(): number { return config.port; } // any: no error, ever
```

```ts right
interface Config { port: number; host: string }

declare const parsed: unknown;
export function loadConfig(source: (v: unknown) => v is Config): Config {
  if (!source(parsed)) throw new Error("invalid config");
  return parsed;
}
```

When the key set genuinely is dynamic (feature flags, per-tenant settings), `Record<string, unknown>`
plus one parser is the ceiling — `unknown` forces the narrowing that `any` skips. [2][3]

## Measure, do not guess

```bash
npx tsc --noEmit --extendedDiagnostics
npx tsc --noEmit --generateTrace $TMPDIR/trace && npx @typescript/analyze-trace $TMPDIR/trace
```

`Check time`, `Instantiations` and `Types` are the numbers that matter. A type that raises
`Instantiations` into the millions is a build-time tax on everyone; the fix is almost always the
budget above, not a compiler flag. [8]

## Escape clause

- A published library whose *purpose* is the type (a schema validator, a `type-fest`-style utility, a
  typed router) is exempt from the budget by definition — but then it needs type-level tests, and the
  complexity is documented as the public contract.
- Generated types (protobuf, OpenAPI, GraphQL codegen) are exempt; regenerate rather than edit.
- Exactly-once `infer` chains that replace a dozen hand-written copies are a fair trade — say which
  dozen in a comment.

## Version note

`infer` variance annotations: TS 4.7. `const` type parameters: TS 5.0. `NoInfer`: TS 5.4. No
complexity-related flag changed in 6.0 or 7.0. [1]

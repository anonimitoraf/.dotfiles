# data-modeling — make illegal states unrepresentable

Most type bugs are not type-system bugs. They are data-model bugs: a shape that permits combinations
the domain forbids, so every consumer re-checks them and one consumer forgets. The fix is at
definition time, once. [7]

## Booleans and optionals are not a state machine

```ts anti
interface RequestState {
  loading: boolean;
  error?: string;
  data?: string;
}
```

That shape allows `{ loading: true, error: "boom", data: "ok" }`, `{ loading: false }`, and every
other permutation. The type has to be re-validated at each use site, and each use site does it
differently.

```ts right
type RequestState =
  | { status: "idle" }
  | { status: "loading" }
  | { status: "ready"; data: string }
  | { status: "error"; message: string };

export function describe(state: RequestState): string {
  if (state.status === "ready") return state.data; // data exists exactly here
  return state.status;
}
```

Four states, four shapes, and the compiler refuses the illegal ones. Adding a field later means
deciding *which* states carry it — which is the conversation you wanted to have anyway.

## Exhaustiveness without a runtime default

A discriminated union plus a `never` check turns "we forgot a case" from a production bug into a
compile error. Adding a variant to the union now breaks every switch that has not handled it.

```ts right
type Shape =
  | { kind: "circle"; radius: number }
  | { kind: "square"; side: number };

export function area(shape: Shape): number {
  switch (shape.kind) {
    case "circle": return Math.PI * shape.radius ** 2;
    case "square": return shape.side ** 2;
    default: {
      const exhaustive: never = shape;
      throw new Error(`unhandled shape: ${JSON.stringify(exhaustive)}`);
    }
  }
}
```

The `throw` is unreachable at runtime; its job is to keep `never` assignable. Enforce it statically
with typescript-eslint `switch-exhaustiveness-check` [6]. Biome has no equivalent.

## Brand what you have validated

A `string` that has been parsed and a `string` that has not are the same type, so the compiler cannot
keep them apart and someone eventually joins a SQL fragment. Branding makes the difference visible at
every signature. [7]

```ts right
declare const brand: unique symbol;
type Brand<T, B extends string> = T & { readonly [brand]: B };

export type UserId = Brand<string, "UserId">;
export type Email = Brand<string, "Email">;

export function parseUserId(raw: string): UserId {
  if (!/^[0-9a-f]{16}$/.test(raw)) throw new Error("invalid user id");
  return raw as UserId; // the only place the assertion is allowed to exist
}

export function parseEmail(raw: string): Email {
  if (!raw.includes("@")) throw new Error("invalid email");
  return raw as Email;
}

declare function loadUser(id: UserId): void;
declare const raw: string;
loadUser(parseUserId(raw)); // must go through the parser
```

Rules that keep this cheap: one parsing function per brand, exported; the brand stays
`declare const … unique symbol` (no runtime cost, no `enum`); never brand what you have not checked.

```ts anti
export type UserId = string; // interchangeable with every other string, including an email address
```

## `null`, `undefined`, absent — pick per field, not per codebase

Google's rule: type aliases "must not include `|null` or `|undefined` in a union type", because a
nullable alias "clouds the source of the original issue" and moves the check far from the value. [2]
So decide at the point of use and say which you mean:

| Meaning | Model |
|---|---|
| "optional, absent is normal" | `theme?: string` |
| "the caller may explicitly clear this" | `theme: string \| null` on an *update* type only |
| "we have no value yet" | absent — do not invent `""` or `0` |

```ts anti
interface Settings { theme?: string | null }     // three meanings, zero clarity
interface Patch { theme: string | null }         // clear it deliberately
```

Deal with the absent value close to where it arises, not three layers up. [2]

## `readonly` is documentation the compiler enforces

```ts right
export interface Order {
  readonly id: string;
  readonly lines: readonly OrderLine[];
}
export interface OrderLine { readonly sku: string; readonly qty: number }

declare const order: Order;
// order.lines.push(...)  // error: readonly
```

Prefer `readonly` on properties whose identity should not change, and `readonly T[]` on arrays you
return from a getter. Do not put `Readonly<T>` everywhere as a reflex — a mutation should be a
*decision* visible in a signature, which is what `readonly` gives you. [8]

## Discriminate on data, not on flags

If two fields always change together, they are one field with a variant. If a field is only valid for
one variant, it belongs inside that variant.

```ts right
type Job =
  | { kind: "scheduled"; runAt: Date }
  | { kind: "immediate" }
  | { kind: "retry"; attempts: number; lastError: string };
```

Adding `attempts: number` to a flat interface would have made `attempts: 0` possible for a job that
never retried — a value that has no meaning and that some consumer will nonetheless read.

## Escape clause

- External data at the boundary is *not* modeled: it is `unknown` until a parser returns a branded,
  discriminated, readonly model. The wire shape lives next to the parser, not in your domain types.
- ORM rows and generated schema types are exempt; map them into domain types rather than teaching the
  rest of the codebase their quirks.
- Single-use local shapes (a function's internal return) may stay structural; the rules here are for
  types that cross a module boundary.

## Version note

`unique symbol`: TS 2.7. Discriminated-union narrowing: TS 2.0+. `in`/`instanceof` narrowing of
`unknown`: TS 4.9. Nothing here changed in 6.0 or 7.0 — but `erasableSyntaxOnly` bans `enum`, which
is the construct these patterns replace (see `modules.md`). [1]

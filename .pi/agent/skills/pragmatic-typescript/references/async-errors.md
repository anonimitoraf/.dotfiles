# async-errors — promises and failures

TypeScript does not model rejection. `Promise<T>` says nothing about why it failed, `await` can throw
anything, and a missing `await` is invisible to the type checker *and* often to the linter. Async
correctness is therefore review discipline plus the few rules below.

## No floating promises

A promise nobody awaits is a rejection nobody handles — and in a short-lived process (CLI, worker,
serverless function) it is also work that may never finish.

```ts anti
declare function save(order: string): Promise<void>;

export function onSubmit(order: string): void {
  save(order); // rejection → unhandled; caller cannot know when it is done
}
```

Pick the intent explicitly, every time:

```ts right
declare function save(order: string): Promise<void>;

// 1. the caller should wait: be async and await it
export async function onSubmit(order: string): Promise<void> {
  await save(order);
}

// 2. genuinely fire-and-forget: say so, and handle failure
export function queue(order: string): void {
  void save(order).catch((err: unknown) => {
    console.error("save failed", err);
  });
}

// 3. fan out: keep the promises and settle them together
export async function submitAll(orders: string[]): Promise<void> {
  await Promise.all(orders.map((order) => save(order)));
}
```

`void` is a marker for reviewers, not a fix: `void promise` still swallows rejections, which is why it
must be paired with `.catch`. Enforcement: typescript-eslint `no-floating-promises` and
`no-misused-promises` (strict-type-checked) [6]; Biome `noFloatingPromises` / `noMisusedPromises`
(`nursery`, `types` domain — experimental, opt-in, slower) [4].

## `async` returns `T`, not `Promise<T>`

```ts anti
export async function load(): Promise<Promise<string>> {
  return Promise.resolve("ok"); // flattening happens at runtime; the type lies to every caller
}
```

```ts right
export async function load(): Promise<string> {
  return "ok";
}
```

The rule is mechanical: inside an `async` function, annotate the *resolved* value. `Awaited<T>` (TS
4.5) is for unwrapping someone else's promise type, not for building your own.

## `Promise.all` vs `allSettled` vs sequential

| Intent | Call | Failure behaviour |
|---|---|---|
| all must succeed, any failure aborts | `Promise.all` | first rejection wins; the rest are abandoned, not cancelled |
| partial results are acceptable | `Promise.allSettled` | never rejects; you narrow on `status` |
| order matters, or rate limits do | `for … of` + `await` | fails fast, one at a time |

```ts right
export async function countAllSettled(ids: string[]): Promise<number[]> {
  const settled = await Promise.allSettled(ids.map(async (id) => id.length));
  return settled.flatMap((result) => (result.status === "fulfilled" ? [result.value] : []));
}
```

`Promise.all` is the one that silently loses information: the rejected promises still run, and their
rejections become unhandled. If partial results matter, `allSettled` and handle both branches.

## `Result` at the boundaries, `throw` inside

Throwing is idiomatic for programmer errors and for anything that should abort. A `Result` is worth it
where failure is a *normal* outcome that a caller must handle: validation, network, parsing user input.

```ts right
export type Result<T, E> = { ok: true; value: T } | { ok: false; error: E };

export function divide(a: number, b: number): Result<number, "div-by-zero"> {
  if (b === 0) return { ok: false, error: "div-by-zero" };
  return { ok: true, value: a / b };
}

const quotient = divide(1, 0);
export const shown = quotient.ok ? String(quotient.value) : quotient.error; // exhaustive by shape
```

Pick one convention per module boundary and write it in the README. What is not acceptable is a
"sometimes throws, sometimes returns null" function — the caller has to guess, and guessing produces
the `catch`-and-ignore you were trying to avoid.

## Throw `Error`, and keep the cause

```ts right min=4.6
export function parseMode(raw: string): "dark" | "light" {
  if (raw !== "dark" && raw !== "light") {
    throw new Error(`invalid mode: ${raw}`);
  }
  return raw;
}

export function loadMode(source: () => string): "dark" | "light" {
  try {
    return parseMode(source());
  } catch (err: unknown) {
    throw new Error("failed to load mode", { cause: err }); // original stack preserved
  }
}
```

`cause` (TS 4.6 / ES2022) is the difference between a stack trace that ends at your wrapper and one
that ends at the real failure. Never `throw "string"` or a bare object: you lose the stack, and
`only-throw-error` (typescript-eslint) rejects it. [6]

## Catch, then narrow — never annotate

```ts right
export function message(err: unknown): string {
  if (err instanceof Error) return err.message;
  return typeof err === "string" ? err : "unknown error";
}
```

`unknown` in `catch` is correct and comes free with `strict`. Typing it `any` re-opens the hole the
whole file is about (`safety.md`). Enforcement: typescript-eslint
`use-unknown-in-catch-callback-variable`, `prefer-promise-reject-errors` [6].

## Sequential `await` in a loop is a smell, not a bug

```ts right
// 200 requests, one at a time: 200 round trips
export async function loadSequential(ids: string[]): Promise<string[]> {
  const out: string[] = [];
  for (const id of ids) out.push(await Promise.resolve(id));
  return out;
}

// same work, bounded concurrency, one round trip's worth of waiting
export async function loadParallel(ids: string[]): Promise<string[]> {
  return Promise.all(ids.map(async (id) => await Promise.resolve(id)));
}
```

Use the loop when the API rate-limits you or when order of effects matters; use the batch when it does
not. Do not "optimize" a loop into `Promise.all` without checking both.

## Escape clause

- Event handlers that legitimately cannot be `async` (DOM listeners returning `void`) use the `void` +
  `.catch` form; that is the sanctioned pattern, not a violation.
- Deliberate fire-and-forget telemetry may drop failures — but with an explicit `.catch(() => {})` and
  a comment saying the loss is intended.

## Version note

`Awaited<T>`: TS 4.5. `useUnknownInCatchVariables` (part of `strict`): TS 4.4. `Error.cause`: TS 4.6 /
ES2022. `Promise.allSettled` types: ES2020 lib. Nothing here changed in 6.0/7.0; the linter coverage
did — Biome's typed promise rules are `nursery` and detect roughly 75% of what typescript-eslint
catches. [1][4]

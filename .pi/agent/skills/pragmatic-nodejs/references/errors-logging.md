# errors-logging — where the failure goes

Node has no framework-level error handling. An error either reaches a `catch` that decides something,
or it becomes an unhandled rejection and the process (or the request) dies with no context.

## Never swallow

```js anti
// the whole-file pattern to delete in review: it "works", nothing is reported, data is lost
export async function save(_row) {
  try {
    throw new Error("disk full");
  } catch {
    return null;
  }
}
console.log(await save({}));
```

A `catch` must do at least one of: recover (return a valid alternative), map (rethrow with context), or
report (log with context and rethrow). Returning `null` and hoping is none of those.

```js right
export async function save(row) {
  try {
    throw new Error("disk full");
  } catch (err) {
    throw new Error(`failed to save row ${row?.id ?? "?"}`, { cause: err });
  }
}
try {
  await save({ id: 7 });
} catch (err) {
  console.log(err.message, err.cause?.message);
}
```

`cause` keeps the original stack. Without it the operator sees your wrapper and never sees the real
failure. [2]

## Do not catch what you cannot handle

```js anti
export function parse(raw) {
  try {
    return JSON.parse(raw);
  } catch {
    return {}; // a broken payload becomes an empty object and flows on
  }
}
console.log(parse("{oops"));
```

```js right
export function parse(raw) {
  const value = JSON.parse(raw); // let it throw: the caller decides what a parse failure means
  if (typeof value !== "object" || value === null) throw new Error("expected an object");
  return value;
}
try {
  parse("{oops");
} catch (err) {
  console.log("rejected at the boundary:", err.name);
}
```

## Aggregate errors instead of losing all but the last

```js right
const results = await Promise.allSettled([
  Promise.resolve("ok"),
  Promise.reject(new Error("first failure")),
  Promise.reject(new Error("second failure")),
]);

const failures = results.flatMap((r) => (r.status === "rejected" ? [r.reason] : []));
if (failures.length > 0) {
  const err = new AggregateError(failures, `${failures.length} of ${results.length} failed`);
  console.log(err.message, err.errors.length); // callers get every failure, not just the last
}
```

`AggregateError` (ES2021) carries every failure; `errors` on the aggregate is iterable, and stack traces
survive. Use it whenever more than one thing can fail at once.

## Logging: structured, levelled, redacted

`console.log` for a CLI is fine. For a service it is a liability: no level, no timestamp, no request
context, and objects that stringify to `[object Object]`.

```js anti
function handle(req) {
  console.log("handling", req); // [object Object], no level, no id
}
handle({ id: 1 });
```

```js right
const levels = { debug: 10, info: 20, warn: 30, error: 40 };

function log(level, msg, fields = {}) {
  if (levels[level] < levels.info) return;
  process.stdout.write(`${JSON.stringify({ level, msg, time: new Date().toISOString(), ...fields })}\n`);
}

function handle(req) {
  log("info", "request", { requestId: req.id, route: "/orders" });
}
handle({ id: "r-1" });
```

In a real service use `pino` (or the repo's existing logger) instead of hand-rolling: it adds levels,
serialisers, redaction of `authorization`/`cookie`/`password` fields, and child loggers for request
context. What matters regardless of library:

| Rule | Why |
|---|---|
| one JSON object per line | log aggregators parse it without regexes |
| never interpolate secrets | `authorization`, `cookie`, `set-cookie`, tokens, `?token=` |
| include a request/tenant id | otherwise an incident is unsearchable |
| log at the boundary, not in every helper | one line per request beats forty |
| `error` for things that page someone, `warn` for things that do not | otherwise `error` means nothing |

## Request-level error handling

```js right
function toResponse(err) {
  if (err?.code === "ENOENT") return { status: 404, body: { error: "not found" } };
  if (err?.name === "ValidationError") return { status: 400, body: { error: err.message } };
  return { status: 500, body: { error: "internal error" } }; // never leak err.message to clients
}
console.log(toResponse(new Error("boom")));
```

Two rules that matter more than the mapping: internal messages never reach the client, and every 5xx
gets a log line with the stack while every 4xx does not need one.

## Escape clause

- CLI tools exit with a message on stderr; structured logging there is noise.
- During a migration, `console.error` beats a handler that hides the error.
- Library code should not log at all — it should throw and let the application decide.

## Version note

`Error.cause`: Node 16.9 / ES2022. `AggregateError`: Node 15 / ES2021. Unhandled rejection behaviour
became fatal-by-default long ago (DEP0018 is history). [1][2][4]

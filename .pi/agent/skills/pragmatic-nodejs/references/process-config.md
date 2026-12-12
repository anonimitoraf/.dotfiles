# process-config — startup, config, shutdown

A Node process has three moments worth designing: how it reads configuration, how it reports failure,
and how it stops. Most production incidents live in the third one.

## Config: read once, validate once, at the top

Environment variables are strings, unvalidated, and mutable at runtime (`process.env.X = ...`). Read
them at startup into a typed object, and fail fast with a clear message.

```js anti
// the pattern that ships the bug: read inline, at the point of use, unvalidated
export function port() {
  return process.env.PORT + 1; // "3000" + 1 === "30001"
}
console.log(port());
```

```js right
const rawPort = process.env.PORT ?? "3000";
const port = Number.parseInt(rawPort, 10);
if (!Number.isInteger(port) || port <= 0 || port > 65535) {
  throw new Error(`invalid PORT: ${rawPort}`);
}
console.log({ port });
```

For anything larger than three variables, validate the whole set in one place and export one frozen
object. A schema library (`zod`, `valibot`, an `satisfies`-checked literal) is fine; hand-rolled is
also fine as long as it is one function and it runs before anything else.

```js right
const schema = {
  PORT: (v = "3000") => {
    const n = Number.parseInt(v, 10);
    if (!Number.isInteger(n) || n <= 0 || n > 65535) throw new Error(`PORT: ${v}`);
    return n;
  },
  LOG_LEVEL: (v = "info") => {
    if (!["debug", "info", "warn", "error"].includes(v)) throw new Error(`LOG_LEVEL: ${v}`);
    return v;
  },
};

const config = Object.freeze(
  Object.fromEntries(Object.entries(schema).map(([k, parse]) => [k, parse(process.env[k])])),
);
console.log(config);
```

`.env` files: `node --env-file=.env` (fails if missing) or `--env-file-if-exists=.env`. [2] Both are
built in; `dotenv` is no longer needed for loading. `process.loadEnvFile(path)` does it from code. [2]

Never commit `.env`. Never log a config object that contains secrets — redact at the boundary.

## Exit codes: 0, 1, or a documented number

| Situation | Code | Note |
|---|---|---|
| success | `0` | the default; do not call `process.exit(0)` mid-flight |
| unhandled failure | `1` | let the error propagate and set `process.exitCode` |
| usage error (bad flag) | `2` | convention; CLIs should agree with their own docs |
| signal | `128 + n` | set by the shell, not by you |

```js anti
// kills the process before stdout/requests flush, and skips the finally blocks
process.exit(0);
```

```js right
// graceful: let the event loop drain, exit naturally
process.exitCode = 0;
console.log("done");
```

`process.exit()` truncates pending writes and in-flight responses. Prefer `process.exitCode` and let the
process end when the event loop is empty. [2]

## Signals: stop accepting, drain, then leave

Every long-running process needs this, and almost no generated code has it.

```js right
const server = { close: (cb) => cb(), on: () => {} }; // stands in for net.Server/http.Server

let shuttingDown = false;
function shutdown(signal) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`received ${signal}, draining`);
  server.close(() => {
    console.log("closed");
    process.exitCode = 0;
  });
  setTimeout(() => {
    console.error("forced close after timeout");
    process.exitCode = 1;
  }, 10_000).unref();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
console.log("ready");
```

Three properties matter: idempotent (two signals do not double-close), bounded (a hung connection cannot
block forever — the `.unref()`'d timer guarantees the process can still exit), and quiet on success
(exit 0 so the supervisor does not report a crash).

`unhandledRejection` and `uncaughtException` are for logging and exiting, not for recovery: the process
state is unknown after either. [3]

```js right
process.on("unhandledRejection", (reason) => {
  console.error("unhandled rejection", reason);
  process.exitCode = 1;
});
console.log("handlers installed");
```

## Workers and clusters

For CPU work, `node:worker_threads` — not `cluster` (that is for scaling a server across cores, and is
usually a container orchestrator's job), and not `child_process` unless you need process isolation. [2]

Never share mutable objects with a worker; send `structuredClone`-able data or a `MessagePort`.

## Escape clause

- Serverless and short-lived scripts do not need graceful shutdown; the platform kills them.
- `process.exit(1)` at the end of a CLI *is* correct when you have already flushed and finished — the
  ban is on exiting mid-flight.
- A supervisor that sends `SIGKILL` after a grace period makes your drain timer redundant; keep it
  anyway, it costs one line.

## Version note

`--env-file`: Node 20.6. `--env-file-if-exists`: later 20.x. `process.loadEnvFile`: same window.
Signals on Windows: only a subset, and `SIGTERM` is not really supported — check before relying on it.
[1][2]

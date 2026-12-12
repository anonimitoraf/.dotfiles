# async-io — streams, files, timeouts, cancellation

Node's async model is cooperative: one blocking call stalls every other request on that process. The
rules below are all one rule — never hold the loop, and never wait forever.

## No sync I/O on the request path

```js anti
import { readFileSync } from "node:fs";

export function readConfigOnce() {
  return readFileSync(new URL(import.meta.url), "utf8").length; // blocks the entire process
}
console.log(readConfigOnce() > 0);
```

`*Sync` is fine in a build script that owns the process and in module top-level initialisation that
runs once before the server starts. It is never fine per request.

```js right
import { readFile } from "node:fs/promises";

const size = (await readFile(new URL(import.meta.url), "utf8")).length;
console.log(size > 0);
```

## Every await gets a timeout

A promise that never settles is a request that never finishes, a socket that is never released, and a
graceful shutdown that becomes a `SIGKILL`.

```js right
try {
  const res = await fetch("http://127.0.0.1:1/", { signal: AbortSignal.timeout(250) });
  console.log(res.status);
} catch (err) {
  console.log("timed out or refused:", err.name); // TimeoutError or TypeError
}
```

`AbortSignal.timeout(ms)` is the shortest correct form; `AbortSignal.any([...])` combines a user cancel
with a deadline. For non-fetch APIs, pass the signal along — most modern Node APIs accept one. [2]

```js right
import { setTimeout as sleep } from "node:timers/promises";

const controller = new AbortController();
const timer = setTimeout(() => controller.abort(), 50);

try {
  await sleep(1000, undefined, { signal: controller.signal });
  console.log("wait finished");
} catch (err) {
  console.log("cancelled:", err.name);
} finally {
  clearTimeout(timer);
}
```

Never `await new Promise((r) => setTimeout(r, ms))` — it cannot be cancelled, and it silently holds the
process open in tests.

## Files: promises, atomic writes, explicit encoding

```js right
import { mkdtemp, rm, writeFile, readFile, rename } from "node:fs/promises";
import os from "node:os";
import path from "node:path";

const dir = await mkdtemp(path.join(os.tmpdir(), "pragmatic-node-"));
try {
  const tmp = path.join(dir, ".state.tmp");
  const final = path.join(dir, "state.json");

  await writeFile(tmp, JSON.stringify({ version: 1 }), { encoding: "utf8", mode: 0o600 });
  await rename(tmp, final); // atomic on the same filesystem: readers see old or new, never half
  console.log(JSON.parse(await readFile(final, "utf8")).version);
} finally {
  await rm(dir, { recursive: true, force: true });
}
```

| Rule | Why |
|---|---|
| write to a temp name, then `rename` | a crash mid-write cannot leave a truncated file |
| always pass an encoding, or handle a `Buffer` | `toString()` on a Buffer defaults to utf8 silently |
| `0o600` for anything with a secret | default mode is world-readable on many systems |
| `rm(dir, { recursive: true, force: true })` in `finally` | temp dirs leak otherwise |

## Streams: pipeline, not manual event wiring

```js right
import { Readable, Writable } from "node:stream";
import { pipeline } from "node:stream/promises";

const chunks = [];
const source = Readable.from(["a", "b", "c"]);
const sink = new Writable({
  write: (chunk, _enc, cb) => {
    chunks.push(String(chunk));
    cb();
  },
});

await pipeline(source, sink);
console.log(chunks.join(""));
```

`stream/promises` `pipeline` propagates errors and destroys every stream in the chain; hand-wired
`.on('error')` chains leak file descriptors and swallowed errors. Prefer `for await (const chunk of
stream)` for reading.

Backpressure is not optional: if you `await` inside a `data` handler instead of using `pipeline`/
`for await`, memory grows without bound under load.

## Concurrency: bounded, always

```js right
async function mapLimit(items, limit, fn) {
  const out = new Array(items.length);
  let next = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (next < items.length) {
      const index = next++;
      out[index] = await fn(items[index], index);
    }
  });
  await Promise.all(workers);
  return out;
}

console.log(await mapLimit([1, 2, 3, 4, 5], 2, async (n) => n * 2));
```

`Promise.all(items.map(fetch))` on 10,000 items opens 10,000 sockets and gets you rate-limited or OOM'd.
Bound it: `mapLimit`, or a pool library the repo already has. Note the loop reads `next++`
synchronously before awaiting, so two workers never take the same item.

## Escape clause

- Build scripts and CLIs may use sync I/O and `execSync` — they own the process.
- `fs.statSync` in a startup path that runs once is fine.
- Tests may use `timers/promises` sleeps with short values; they should still be cancellable.

## Version note

`AbortSignal.timeout`: Node 17.3. `AbortSignal.any`: Node 20.3. `stream/promises`: Node 15.
`fs/promises` `mkdtemp`/`rm` with `recursive`: Node 14+. `fetch` global: Node 18+. [1][2]

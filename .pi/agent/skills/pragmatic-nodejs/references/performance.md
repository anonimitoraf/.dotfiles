# performance — measure, then change one thing

Node is fast until one thing blocks the loop. Almost every "Node is slow" incident is one of: a sync
call, an unbounded concurrency, a CPU-heavy loop on the request path, or a cache that recomputes.

Profile first. The commands below produce evidence; opinions about micro-optimisation do not.

```bash
node --cpu-prof --cpu-prof-dir=./prof app.js     # write a .cpuprofile, open in DevTools/chrome://inspect
node --prof app.js && node --prof-process isolate-*.log > report.txt
node --trace-gc app.js                            # is this a GC problem?
node --run bench                                  # package.json scripts.bench, no npm overhead
```

## Blocking the loop is the bug

```js anti
import { createHash } from "node:crypto";

export function hashMany(items) {
  return items.map((s) => createHash("sha256").update(s).digest("hex")); // sync, thousands of ms
}
console.log(hashMany(["a", "b"]).length);
```

```js right
import { createHash } from "node:crypto";
import { promisify } from "node:util";
import { scrypt } from "node:crypto";

const scryptAsync = promisify(scrypt);
await scryptAsync("password", "salt", 32); // the expensive primitives have async forms
console.log(createHash("sha256").update("a").digest("hex").length);
```

Rule of thumb: anything over ~10 ms per call on the request path belongs in a worker, a queue, or an
async API. CPU-bound loops over large JSON, image processing, compression, and crypto are the usual
suspects.

## Workers for CPU, not for I/O

```js right min=20
import { Worker, isMainThread, parentPort } from "node:worker_threads";

if (isMainThread) {
  const worker = new Worker(new URL(import.meta.url));
  worker.on("message", (sum) => {
    console.log("sum from worker:", sum);
    worker.terminate();
  });
} else {
  let sum = 0;
  for (let i = 0; i < 1_000; i += 1) sum += i;
  parentPort.postMessage(sum);
}
```

Workers cost ~10–30 MB each and a startup handshake. For I/O concurrency do **not** reach for workers —
`await` is the concurrency primitive, and `Promise.all` with a bound is usually enough.

## Caches: bound them and key them correctly

| What | Tool | Failure mode |
|---|---|---|
| expensive pure function | `Map` with an LRU bound | unbounded growth → OOM |
| per-request memo (dedupe) | `cache()` in React land; a `Map` keyed by request id | caching across requests leaks data |
| module load cost | `NODE_COMPILE_CACHE=./.cache/node` | disk growth; ignore the dir in git | [2] |
| db/HTTP | the client's pool | a pool of 1 serialises everything; a pool of 5000 exhausts the db |

```js right
const lru = new Map();
const LIMIT = 2;
function memo(key, compute) {
  if (lru.has(key)) {
    const hit = lru.get(key);
    lru.delete(key);
    lru.set(key, hit);
    return hit;
  }
  const value = compute();
  lru.set(key, value);
  if (lru.size > LIMIT) lru.delete(lru.keys().next().value);
  return value;
}
memo("a", () => 1);
memo("b", () => 2);
memo("c", () => 3);
console.log(lru.size);
```

`NODE_COMPILE_CACHE` (Node 22+) caches V8 compilation artifacts across runs; it is the single cheapest
startup win available and needs one env var. There is also `module.enableCompileCache()` from code. [2]

## Measure what the user feels

| Metric | Where |
|---|---|
| p50/p95/p99 latency per route | `perf_hooks.performance`, or the APM already installed |
| event-loop delay | `perf_hooks.monitorEventLoopDelay()` — sustained > 100 ms means something is blocking |
| memory after a soak | `process.memoryUsage().heapUsed` over time; a monotonic climb is a leak |
| startup time | `node --cpu-prof` on a cold start, or `time node app.js` |

```js right
import { monitorEventLoopDelay } from "node:perf_hooks";

const h = monitorEventLoopDelay({ resolution: 10 });
h.enable();
await new Promise((r) => setTimeout(r, 30));
h.disable();
console.log("max event loop delay (ms):", Math.round(h.max / 1e6));
```

## Escape clause

- A batch job that blocks its own (dedicated) process is not a problem — isolation is the fix, not async.
- Micro-benchmarks on `for` vs `forEach` are not worth the review time; profile real work.
- `--max-old-space-size` is a stopgap, not a fix: if the heap grows, find the retained reference.

## Version note

`NODE_COMPILE_CACHE`: Node 22. `module.enableCompileCache`: 22.8+/20.19. `monitorEventLoopDelay`:
Node 11.10. `--cpu-prof`: Node 12. Workers stable since 12. [1][2]

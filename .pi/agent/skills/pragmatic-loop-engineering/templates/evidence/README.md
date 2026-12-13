# Evidence harness templates

Copy the ones you need into the repo as `.pi/pragmatic-loop-engineering/evidence/`, then adapt. Keep the
`run.sh` contract: `$1` is an empty output directory, and each row appends exactly one line to
`$1/status.tsv`.

| file | for |
|---|---|
| `run.sh` | the one command. `capture-evidence.sh` calls it and checks the result. |
| `example.spec.ts` | frontend behavior — Playwright, deterministic, screenshot + DOM text |
| `example.api.sh` | backend endpoints — `curl`, records status **and** body |
| `example.sql.sh` | data in the database — one read-only `SELECT`, output is the artifact |
| `lib/pacing.ts` | the paced `test`/`expect` a UI spec should import, so a recording is watchable |

## Pace the browser like a person

A run's video is an artifact a human watches, so it must be watchable. Import `test` and `expect`
from `lib/pacing.ts` instead of `@playwright/test`:

```ts
import { test, expect } from './lib/pacing';
import { db, guard, shot, submitCode } from './harness';
```

Every click, press, hover and select pauses `PL_PACE_CLICK_MS` (default **1000 ms**) on both sides,
and `fill()` becomes real typing at `PL_PACE_TYPE_MS` per character (default **250 ms**).
`PL_PACE=off` restores full speed for a run that only needs the verdict.

Because a 280-character description now takes ~70 seconds to type, the config has to match:
`timeout: 180_000`, `actionTimeout: 20_000`, `expect: { timeout: 20_000 }`. A timeout left at 45s
turns pacing into a flaky suite, and a flaky suite is a harness nobody trusts.

## Rules that keep evidence honest

1. **The harness is written at stage 1, before implementation.** An implementer that writes the
   screenshot script can make the screenshot say anything.
2. **Capture never mutates what it measures.** Read-only queries; no writes to the app under
   test. The psql template enforces this twice (statement check + `BEGIN READ ONLY`).
3. **Deterministic.** Fixed viewport, animations off, fixed locale/timezone, seeded data. If two
   runs of the same commit produce different artifacts, the human cannot tell a real change from
   noise.
4. **Failure paths are rows too.** The happy path is the easy half.
5. **A missing `status.tsv` line is a missing artifact**, not a pass. `capture-evidence.sh`
   reports it as missing and fails the capture.

## One command

```bash
.pi/pragmatic-loop-engineering/evidence/run.sh /tmp/out   # manual
scripts/capture-evidence.sh <slug>        # the real thing, into .pi/pragmatic-loop-engineering/runs/<sha>/
```

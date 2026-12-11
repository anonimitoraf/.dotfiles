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

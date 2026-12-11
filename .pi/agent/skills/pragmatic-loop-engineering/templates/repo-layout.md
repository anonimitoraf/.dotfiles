# per-repo layout

Every repo gets the same tree under `.pi/`, next to Pi's project config, so a run's bookkeeping
never clutters the repo root. A new run reads it first and extends it — never writes a second
harness.

```
.pi/pragmatic-loop-engineering/
  specs/<slug>.md        the spec: DoD, evidence plan, severity, round log
  evidence/              capture scripts, committable, reused across runs
    run.sh               the one command: runs every capture into $1
    *.spec.ts            playwright
    *.api.sh             curl
    *.sql.sh             psql, read-only
  runs/<sha>/            artifacts for that commit — path names the code that produced them
    status.tsv           `<row>\tPASS|FAIL[\t<detail>]`
  proof/                 failing-first evidence
    harness.txt          the bootstrapped harness proven red
    <row>.txt            each test failing before the implementation existed
  findings/<n>.json      reviewer output per round
  diff/                  tests.diff, impl.diff
  logs/  state/          runner output and exit codes
    <label>.log          live stream: text, thinking, tool calls, tool results
    <label>.answer.md    the stage's final answer, clean
    <label>.exit         state/ — the only completion signal the loop trusts
  signoff.md             the page the human approves
```

`.gitignore` inside the repo should carry:

```
.pi/pragmatic-loop-engineering/runs/
.pi/pragmatic-loop-engineering/logs/
.pi/pragmatic-loop-engineering/state/
.pi/pragmatic-loop-engineering/diff/
```

Commit `specs/`, `evidence/`, `proof/`, `findings/`, and `signoff.md`: those are the record of
how "done" was decided, and they are what a later run reads.

## run.sh contract

```bash
#!/usr/bin/env bash
# $1 = output directory (already created and empty)
set -uo pipefail
out=$1
status="$out/status.tsv"
: > "$status"
row() { printf '%s\t%s' "$1" "$2" >> "$status"; [ -n "${3:-}" ] && printf '\t%s' "$3" >> "$status"; echo >> "$status"; }
```

Each capture writes its artifact into `$out` and appends exactly one line to `$status`.
A missing line is a missing artifact: `check-evidence` fails the row.

Exit code of `run.sh` is ignored — `status.tsv` is the verdict, so one red row does not hide the
rest.

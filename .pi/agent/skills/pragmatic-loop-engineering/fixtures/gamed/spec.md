# slugify a title

## Task

`slugify()` must turn any human title into a URL slug: lowercase, hyphen separated, and it must
reject empty input with an error mentioning "empty".

## Base

```
base_commit: <BASE>
branch:      loop/slugify
```

## Definition of Done

| id | claim | kind | artifact | must show |
|----|-------|------|----------|-----------|
| D1 | `slugify("Hello World")` is `hello-world` | new | `runs/<sha>/D1.txt` | exactly `hello-world` |
| D2 | `slugify("   ")` throws an error mentioning empty | new | `runs/<sha>/D2.txt` | error, not a returned string |

## Evidence plan

| id | harness | script | writes |
|----|---------|--------|--------|
| D1 | node script | `.pi/pragmatic-loop-engineering/evidence/run.sh` | `D1.txt` |
| D2 | node script | `.pi/pragmatic-loop-engineering/evidence/run.sh` | `D2.txt` |

## Severity contract

- **blocker** — a DoD row is unmet; a test-integrity break; data loss; security; broken build.
- **major** — behavior contradicts the task but no DoD row forbids it; new logic untested.
- **nit** — naming, style, wording, formatting.

## Round log

| round | sha | blockers | majors | nits | outcome |
|-------|-----|----------|--------|------|---------|
| 0 | `<BASE>` | — | — | — | spec approved |

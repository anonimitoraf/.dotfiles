# <deliverable title>

> One spec per run. Fill every section — `scripts/spec-lint.sh` refuses the review while anything
> is missing, and a row without an artifact is a wish.
>
> Plain words, one claim per sentence, real numbers. Filler ("robust", "seamless", "various",
> "as appropriate") fails the linter, because a row a tester cannot check is a row that is not done.

## Task

What is being delivered, in two or three sentences. Plain language, no design.

## Why

What triggered this, and what it costs to do nothing. One paragraph. If the answer is "it is
annoying", say that — it tells the reviewer how much scope creep is tolerable.

## Base

```
base_commit: <git rev-parse HEAD at spec time>
branch:      loop/<slug>
```

## Out of scope

Things a reasonable person might expect to be included, and are not. Each one names who decided.

- password reset emails — decided: human, 2026-06-07
- rate limiting on signup — decided: out of scope for this run

## Requirements

Numbered, testable, each ending with where it is proven: `→ D<n>`, `→ manual`, or
`→ out of scope`.

- **R1** — a new user can sign up with email and password `→ D1`
- **R2** — a bad email is rejected with an inline message `→ D3`
- **R3** — an existing user can still log in unchanged `→ D4`
- **R4** — signup writes exactly one row `→ D2`

## Definition of Done

One row per claim a human must be able to check at the end. `kind` is `new` (must be red before
the work) or `guard` (already true, must stay true). Include failure paths.

| id | claim | kind | artifact | must show |
|----|-------|------|----------|-----------|
| D1 | a new user can sign up | new | `runs/<sha>/signup.png` | success state visible; `users.txt` shows exactly 1 matching row |
| D2 | the signup persists in the database | new | `runs/<sha>/users.txt` | exactly 1 row, email matches, timestamp inside the run window |
| D3 | a bad email is rejected | new | `runs/<sha>/signup-bad.png` + `users.txt` | error visible **and** row count unchanged |
| D4 | existing login still works | guard | `runs/<sha>/login.png` | dashboard visible |

## Edge cases

Every case ends with `→ D<n>` (someone must test it) or `→ out of scope` (someone decided).

- empty email and empty password submitted → out of scope
- email differing only by case → D3
- 10MB password → out of scope
- double-click on submit → D1 (idempotency: one row, not two)
- javascript disabled → out of scope
- unicode name with combining characters → D1

## Evidence plan

One line per DoD row. The harness is written now, in stage 1, before any implementation.

| id | harness | script | writes |
|----|---------|--------|--------|
| D1 | playwright | `.pi/pragmatic-loop-engineering/evidence/signup.spec.ts` | `signup.png`, `signup.dom.txt` |
| D2 | psql (read-only SELECT) | `.pi/pragmatic-loop-engineering/evidence/users.sql.sh` | `users.txt` |
| D3 | playwright + psql | `.pi/pragmatic-loop-engineering/evidence/bad-email.spec.ts` | `signup-bad.png`, `users.txt` |
| D4 | playwright | `.pi/pragmatic-loop-engineering/evidence/login.spec.ts` | `login.png` |

`evidence/run.sh` runs all of them into `$1` and appends `status.tsv`:

```
D1	PASS
D2	FAIL	expected 1 row, found 0
```

## Assumptions

Every guess, with how sure you are and what breaks if you are wrong. `confidence:` is required;
`spec-lint` will refuse the review without it.

- **A1** — password minimums stay as they are today. `confidence: high`
- **A2** — an unknown email returns 200, not 404, to avoid account enumeration. `confidence: medium` — if wrong, D3 changes
- **A3** — the signup form is the only entry point; there is no mobile client. `confidence: low` — if wrong, R2 needs a second row

## Interfaces

What must not change. These become `guard` rows.

- `POST /api/auth/login` request and response shapes unchanged
- `users` table columns are additive only; no renames, no drops
- `AUTH_SECRET` env var name unchanged

## Non-functional

- performance: signup responds in under 500ms locally — not a DoD row, no number agreed
- a11y: form fields keep their labels; focus moves to the first error
- i18n: English only for now
- observability: one log line `signup ok <user-id>` — checked manually
- rollback: the change is additive, so `git revert` is the escape hatch

## Severity contract

Written here, at stage 1. The reviewer classifies against these words, not its own taste.

- **blocker** — a DoD row is unmet; a test-integrity break; data loss; security; broken build;
  a `guard` row that regressed.
- **major** — behavior contradicts the task but no DoD row forbids it; new logic untested; an
  error path unhandled.
- **nit** — naming, style, wording, formatting, comment quality. The fixer never sees these.

## Test-integrity requirements

- Every `new` row's test must have a recorded failing run in `proof/<id>.txt`.
- Tests may be added or strengthened at any time. Removing an assertion, deleting a case, adding
  `.skip`/`.only`, raising a timeout, or regenerating a snapshot is a **blocker**.
- A test whose expected value is computed by the code under test is a blocker.

## Notes for the reviewer

Anything not obvious from the diff: pre-existing breakage, deliberate oddities, files that look
wrong but are not.

## Open questions

Must be empty when this is presented. Each line must be `- none` or end with `accepted: <reason>`.
`spec-lint` refuses the review otherwise, because "we will figure it out" is how a loop spends
three rounds arguing about intent.

- none

## Round log

Append one line per round. Never edit earlier lines.

| round | sha | blockers | majors | nits | outcome |
|-------|-----|----------|--------|------|---------|
| 0 | `<base>` | — | — | — | spec approved |

# Rule template

Copy this shape for every new rule.

---

## Rule name — the one-line imperative

**Why** — two or three lines: what breaks in production, in operator terms.

**Wrong** — the pattern an LLM emits, and the failure it hides. `wrong` when Node rejects it, `anti`
when Node happily runs it (that acceptance is the lesson).

```js wrong
// must exit non-zero
```

**Right**

```js right
// must exit 0
```

**When the ban does not apply** — the escape clause. Every rule has one; without it people route
around the rule instead of fixing the code.

**Version note** — `added in vX · stable since vY · removed in vZ`. Check it, do not recall it. [1][2]

## Authoring rules

1. One rule per heading. If a rule needs "and", it is two rules.
2. The `why` goes above the code.
3. Examples run. No `...`, no network, no writes outside `os.tmpdir()`.
4. `anti` fences must exit 0. If Node rejects the pattern, it is not a ban worth writing — it is
   already an error.
5. Never assert a version fact from memory. [1][2]
6. Name the API or flag exactly (`node:test`, `--env-file-if-exists`, `AbortSignal.timeout`).
7. 60–160 lines per file. Past that, the file has two topics.
8. Every claim carries a source number from `SKILL.md`.
9. Prefer deleting a rule to qualifying it.

# Rule template

Copy this shape for every new rule. Delete the notes.

---

## Rule name — the one-line imperative

**Why** — two or three lines. What goes wrong in practice, in the reader's terms, not theory.

**Wrong** — the pattern an LLM actually emits, and the specific failure it hides. Use `wrong` when the
compiler rejects it, `anti` when the compiler accepts it and that acceptance *is* the lesson.

```ts wrong
// fragment: the harness requires that this fails to compile
```

or

```ts anti
// the banned pattern: the harness requires that this compiles, proving tsc will not stop you
```

**Right** — the smallest thing that fixes it, not a redesign.

```ts right
// fragment: the harness requires that this compiles on TS 5.9 and TS 7.x
```

**When the ban does not apply** — the escape clause. Every rule here has one; a rule without an
escape clause becomes a rule people route around. Name the concrete case, e.g. a generated file, a
migration shim, a type-level test.

**Version note** — `Added in 5.0 · default changed in 6.0 · removed in 7.0`. Say "unchanged since
4.x" when it is. If the rule depends on a version, the example fence carries `min=`/`max=`.

---

## Authoring rules

1. One rule per heading. If a rule needs "and", it is two rules.
2. The `why` goes above the code. A reviewer reads the reason, not the diff.
3. Wrong and right are **complete enough to compile** — no `...` inside a checked fence. Fragments
   belong in `.ts ignore` fences.
4. `anti` fences must compile. If the compiler rejects the banned pattern, it is not a ban worth
   writing down — it is already an error.
5. Never assert a version fact from memory. Check it, then write the note. [1][4][6]
6. Name the enforcement where one exists: a rule id beats an adjective. Biome ids come from [4],
   typescript-eslint ids from [6].
7. 60–200 lines per file. Past that, the file has two topics — split it, or cut the weakest example.
8. Every claim carries a source number from `SKILL.md`. No number, no claim.
9. Prefer deleting a rule to qualifying it. A rule that needs three exceptions is not a rule yet.

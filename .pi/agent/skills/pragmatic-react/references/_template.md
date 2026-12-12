# Rule template

Copy this shape for every new rule.

---

## Rule name — the one-line imperative

**Why** — two or three lines: what breaks for the user, in their terms.

**Wrong** — the pattern an LLM emits. Use `wrong` when it violates a lint rule (the harness proves the
rule fires), `type-error` when it is a type mistake, `anti` when nothing catches it at all.

```tsx wrong rule=react-hooks/rules-of-hooks
// the harness requires this rule id in the lint output
```

**Right**

```tsx right
// must type-check and lint clean
```

**When the ban does not apply** — the escape clause. Every rule has one; without it people route around
the rule instead of fixing the code.

**Version note** — `React 19 · compiler on/off · hooks plugin v7`. Verify with the commands in
`SKILL.md`, do not recall.

## Authoring rules

1. One rule per heading. If a rule needs "and", it is two rules.
2. The `why` goes above the code, in user terms ("the list reorders and the input loses focus").
3. Examples are complete components or hooks — no `<...>` placeholders inside a checked fence.
4. `wrong` fences must trip a named rule. If no rule catches the pattern, say so and use `anti`.
5. Never assert a version fact from memory. [1][4]
6. Prefer React's own vocabulary: render, commit, effect, event handler, transition, boundary.
7. 60–210 lines per file. Past that, the file has two topics.
8. Every claim carries a source number from `SKILL.md`.
9. Compiler-era advice must say which case it applies to (compiler on or off). Half of the old advice
   is now wrong only when the compiler is on.

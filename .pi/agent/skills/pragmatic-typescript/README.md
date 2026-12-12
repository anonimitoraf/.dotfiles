# pragmatic-typescript

A skill for writing TypeScript that survives review: the bans, the budgets, and — more importantly —
the habit of checking a version fact instead of recalling one.

## Why it exists

Language models write TypeScript from memory, and that memory is one or two majors behind. TS 6.0
changed five compiler defaults; TS 7 removed everything 6.0 deprecated; `typescript-eslint` still peer-
caps at `typescript <6.1.0` while Biome now does type-aware linting with its own inference. An agent
that "remembers" the state of this ecosystem is confidently wrong in ways that look like competence.

So the skill has two halves:

1. **Rules that are cheap to state and easy to enforce** — `any`, `as`, `!`, `enum`, `@ts-ignore`,
   type-level cleverness. Each maps to a real linter rule id, or to an explicit "this one is review
   discipline".
2. **A retrieval discipline** — every claim carries a source number, and the version-sensitive ones
   carry a command to run first.

It is deliberately opinionated, in the style of `pragmatic-loop-engineering`: refusals rather than
suggestions, tables rather than prose. Advice that cannot be wrong is advice that cannot help.

## Layout

```
SKILL.md                  the router: retrieval preamble, sources, Step 0, bans, budget, checklist
references/
  _sections.md            rule index, source disagreements, fence conventions
  _template.md            the shape a new rule must take
  environment.md          archetype detection, version → toolchain routing
  tsconfig.md             strict family, presets, TS 6 defaults, TS 7 removals
  safety.md               the escalation ladder out of a type error
  complexity.md           the type budget, with wrong/right pairs
  data-modeling.md        illegal states, branded parsers, exhaustiveness
  inference.md            what to annotate, satisfies vs as
  generics.md             earning the type parameter
  modules.md              ESM/CJS, type-only imports, publishing
  async-errors.md         promises, Result, cause chains
  tooling-ci.md           Biome, Vitest, the CI order, the TS-version gate
scripts/
  check-snippets.mjs      compiles every example (the accuracy harness)
  audit.sh                read-only project summary
```

## The snippet harness

`references/*.md` fences carry an expectation, so the examples are executable claims rather than
decoration:

| Fence | Requirement |
|---|---|
| ```` ```ts right ```` | compiles |
| ```` ```ts wrong ```` | fails to compile |
| ```` ```ts anti ```` | **compiles** — the banned pattern the compiler happily accepts |
| ```` ```ts ignore ```` | not compiled |

Version gates are allowed (`min=5.0`, `max=5.9`). The compiler flags are the ones the skill preaches:
`--strict --erasableSyntaxOnly --noUncheckedIndexedAccess --noImplicitOverride --noFallthroughCasesInSwitch`,
with `--lib esnext,dom` and no `@types/node`, so a snippet that needs a Node global fails loudly rather
than sneaking into a document that claims to be portable.

```bash
node scripts/check-snippets.mjs              # all references, TS 5.9 + TS 7
node scripts/check-snippets.mjs --file safety.md
node scripts/check-snippets.mjs --fixtures   # the two archetype fixtures, --showConfig only
node scripts/check-snippets.mjs --reinstall  # drop the cached compilers
```

Compilers are installed under `$TMPDIR/pragmatic-typescript/tsc-cache` on first run and reused;
nothing is written outside the OS temp directory and nothing is added to any project. `anti` fences are
the interesting ones: if the compiler ever starts rejecting one, the ban it illustrates has become
ordinary type checking and the rule can be deleted.

## Adding a rule

1. Copy `references/_template.md` into the file for the right aspect.
2. Write the rule, the why, one `wrong`, one `right`, the escape clause, the version note, sources.
3. Give each fence a tag. Run `node scripts/check-snippets.mjs --file <file>.md`.
4. Add it to the index in `_sections.md` and, if it changes priority, to the table in `SKILL.md`.

A rule without an escape clause becomes a rule people route around. A rule without a source number is
an opinion, not a rule.

## Updating it

Version facts rot fastest. When a new TypeScript major or a linter major lands:

```bash
npm view typescript version
npm view typescript-eslint peerDependencies
npx @biomejs/biome --version
```

Then re-run the harness — a compiler upgrade that breaks a `right` example is the skill telling you it
has gone stale, which is the entire point of building the harness.

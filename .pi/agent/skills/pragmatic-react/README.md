# pragmatic-react

A skill for React code that survives the compiler era: pure renders, effects that synchronise instead of
computing, and no manual memoization where the build already does it.

## Why it exists

React 19 plus the compiler moved the goalposts, and most advice in circulation predates both:

- **React 19** adds `use`, actions (`useActionState`, `useOptimistic`), `ref` as a prop, and deprecates
  `forwardRef`. [5]
- **React Compiler** (`babel-plugin-react-compiler` 1.0.0) memoizes automatically, so `useMemo`,
  `useCallback` and `memo` become noise — and impurity becomes a correctness problem. [3]
- **eslint-plugin-react-hooks v7** ships **17** rules, not the old two: `purity`, `immutability`, `refs`,
  `globals`, `set-state-in-effect`, `static-components`, `preserve-manual-memoization`, and more. [4]
- The rule enforced at review time is often no longer "did you memoize" but "is this render pure".

So every claim carries a source, and the version facts ship as commands (`npm view react version`,
`npm view eslint-plugin-react-hooks version`, compiler detection).

## Layout

```
SKILL.md              router: retrieval, sources, Step 0, bans, category table, review checklist
references/
  _sections.md        rule index, disagreements, fence conventions
  _template.md        the shape a new rule takes
  effects.md          does this need an effect at all; key-reset; useEffectEvent; fetching
  state.md            minimal state, derived values, reducers, context, immutability
  rendering.md        purity, keys, conditionals, static components, deferred values
  hooks.md            rules of hooks, custom hooks, external stores, transitions, refs
  compiler.md         what the compiler does, directives, adoption order, what it does not do
  components.md       props design, composition, ref as prop, boundaries, Suspense
  typescript.md       props, ComponentProps, events, refs, children, generics
  accessibility.md    semantic elements, labels, focus, dialog
  testing.md          query priority, user-event, act, what not to assert
  environment.md      React version / rendering model / compiler matrix
scripts/
  check-snippets.mjs  type-checks and lints every example
  audit.sh            read-only project summary
```

## The snippet harness

Examples are verified against real tooling, not described:

| Fence | Requirement |
|---|---|
| ```` ```tsx right ```` | `tsc --strict --jsx react-jsx` passes **and** no lint errors |
| ```` ```tsx wrong ```` | at least one lint error |
| ```` ```tsx wrong rule=react-hooks/set-state-in-effect ```` | that exact rule fires |
| ```` ```tsx anti ```` | compiles **and** lints clean — the banned pattern nothing catches |
| ```` ```tsx type-error ```` | `tsc` fails |
| ```` ```tsx ignore ```` | not checked (test code, fragments, config) |

The lint pass runs `eslint-plugin-react-hooks` `recommended-latest` (17 rules) plus
`eslint-plugin-jsx-a11y` recommended, with `@typescript-eslint/parser`. Toolchain deps are installed into
`$TMPDIR/pragmatic-react/cache` on first run.

```bash
node scripts/check-snippets.mjs                  # everything
node scripts/check-snippets.mjs --file effects.md
node scripts/check-snippets.mjs --reinstall      # refresh the cached toolchain
```

`anti` fences are the interesting ones: they document the patterns that no rule catches (index keys,
`&&` with a number, a prop mirrored into state), which is exactly where human review still matters.

## Auditing a project

```bash
scripts/audit.sh path/to/repo
```

Prints React / `@types/react` / hooks-plugin / compiler versions, the rendering model, hook usage counts,
and anti-pattern counts (index keys, `forwardRef`, `React.FC`, disabled `exhaustive-deps`,
`document.querySelector`, `dangerouslySetInnerHTML`, `: any`), plus a heuristic for components defined
inside components. Read-only.

## Adding a rule

1. Copy `references/_template.md` into the right aspect file.
2. Rule, why, a `wrong` (with the rule id it must trip), a `right`, escape clause, version note, sources.
3. `node scripts/check-snippets.mjs --file <file>.md` — if no rule catches the pattern, tag it `anti` and
   say so.
4. Add it to `_sections.md`, and to the bans table in `SKILL.md` if it is a refusal.

## Keeping it honest

```bash
npm view react version
npm view eslint-plugin-react-hooks version
node -p "require('./package.json').devDependencies?.['babel-plugin-react-compiler'] ?? 'compiler off'"
```

Every new hooks-plugin major adds rules; every new React minor adds hooks. Re-run the harness after
either, and let a failing `right` example tell you what changed.

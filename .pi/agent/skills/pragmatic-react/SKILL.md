---
name: pragmatic-react
description: Load BEFORE writing, editing, reviewing or debugging any React code — components, hooks, JSX/TSX, state, effects, context, refs, forms, lists, or React performance questions. Also load before answering questions about React versions (17/18/19), the React Compiler, eslint-plugin-react-hooks, memo/useMemo/useCallback, Server Components vs client components, or React testing. Covers rules of hooks, rendering purity, effect misuse and compiler-era memoization.
---

# pragmatic-react

React 19 plus the compiler changed what "best practice" means. Manual memoization is now the compiler's
job, effects are for synchronisation only, `forwardRef` is on its way out, and the hooks lint plugin
ships 17 rules instead of 2. Advice that predates any of that is worse than no advice.

Read a file from `references/` when the table in *Categories* sends you there. Do not read all ten.

## Retrieve, do not recall

```bash
npm view react version                       # 19.3.1 at the time of writing
npm view eslint-plugin-react-hooks version   # 7.1.1 — 17 lint rules, two presets
node -p "Object.keys(require('./package.json').dependencies||{}).filter(d=>d.startsWith('react'))"
node -p "require('./package.json').devDependencies?.['babel-plugin-react-compiler'] ?? 'no compiler'"
```

Framework questions (routing, RSC boundaries, data fetching) belong to the framework skill —
`nextjs-on-cloudflare` for Next/vinext. This skill owns the component layer.

## Sources

| # | Source | Used for |
|---|---|---|
| 1 | react.dev Learn — https://react.dev/learn | state structure, purity, effects, "you might not need an effect" |
| 2 | react.dev Reference → Rules — https://react.dev/reference/rules | Rules of React: purity, no side effects in render, hooks rules |
| 3 | React Compiler — https://react.dev/learn/react-compiler (+ installation, directives) | what the compiler does, `"use memo"`, what to stop writing |
| 4 | eslint-plugin-react-hooks — https://react.dev/reference/eslint-plugin-react-hooks | the 17 lints, `recommended` vs `recommended-latest` |
| 5 | React 19 API reference — https://react.dev/reference/react | `use`, `useOptimistic`, `useActionState`, `useEffectEvent`, ref-as-prop |
| 6 | Testing Library — https://testing-library.com/docs/queries/about/ · https://testing-library.com/docs/guiding-principles | query priority, user-event |
| 7 | eslint-plugin-jsx-a11y — https://github.com/jsx-eslint/eslint-plugin-jsx-a11y | the a11y rules worth enabling |
| 8 | @types/react 19 — https://www.npmjs.com/package/@types/react | prop/ref/event typings |

Verified for this skill: `react` 19.3.1, `@types/react` 19.3.3, `eslint-plugin-react-hooks` 7.1.1,
`babel-plugin-react-compiler` 1.0.0, `@testing-library/react` 16.3.3. [1][4]

## Step 0 — detect, never ask

| Fact | Where | Why it changes the answer |
|---|---|---|
| React major | `package.json`, `npm view react version` | 19 has `use`, actions, ref-as-prop; 17 has neither |
| rendering model | Next/Vite/RSC, `"use client"` boundaries | RSC changes where state, effects and fetching live at all |
| compiler on? | `babel-plugin-react-compiler`, vite/babel config | decides whether `useMemo`/`useCallback`/`memo` are noise |
| hooks plugin version | `eslint-plugin-react-hooks` | v7 adds the compiler lints; v5 does not |
| existing state lib | `zustand`/`jotai`/`redux`/`@tanstack/query` | decide between local state and the lib that is already there |
| test setup | `@testing-library/react`, `vitest`, `jest` | query style and `act` behaviour |

## Hard bans — refuse, do not improvise

| Ban | Instead | Enforcement |
|---|---|---|
| `useEffect` to compute derived state | compute during render | `react-hooks/set-state-in-effect` [4] |
| state synced from props via effect | derive it, or `key` to reset | `react-hooks/set-state-in-effect` [4] |
| array index as `key` | stable id from the data | review |
| mutating props/state objects | new object, or `useReducer` | `react-hooks/immutability` [4] |
| conditional hooks / hooks in loops | hoist, or extract a component | `react-hooks/rules-of-hooks` [4] |
| `forwardRef` in new code | `ref` as a prop (React 19) | review [5] |
| `React.FC` for new components | plain function with typed props | review (no rule catches it) |
| fetching data inside `useEffect` in a framework app | framework loader/RSC/query lib | review |
| `document.querySelector` / direct DOM writes in render | `ref` + effect | `react-hooks/purity` [4] |
| side effects during render (`Math.random()`, `Date.now()`, DOM reads, module writes) | event handler, effect, or module scope | `react-hooks/purity`, `react-hooks/globals` [4] |
| `useMemo`/`useCallback`/`memo` with the compiler enabled | delete them; the compiler memoizes | `react-hooks/preserve-manual-memoization` warns [4] |
| components defined inside components | define at module scope | `react-hooks/static-components` [4] |
| `any` on props, `as` on event targets | type the props; `e.currentTarget` | `pragmatic-typescript` |

## Categories — read one when the situation matches

| Pri | File | Read it when |
|---|---|---|
| 1 | `references/effects.md` | an effect is being written, or a bug smells like one |
| 2 | `references/state.md` | choosing state shape, syncing, resetting, reducers, context |
| 3 | `references/rendering.md` | purity, keys, lists, conditional rendering, render cost |
| 4 | `references/hooks.md` | writing a custom hook, or a hook rule is failing |
| 5 | `references/compiler.md` | compiler enabled/being enabled, or memo decisions |
| 6 | `references/components.md` | props design, composition, refs, error boundaries, Suspense |
| 7 | `references/typescript.md` | typing props, refs, events, children, generics |
| 8 | `references/accessibility.md` | interactive UI, forms, focus, keyboard |
| 9 | `references/testing.md` | writing or fixing component tests |
| 10 | `references/environment.md` | Step 0 in full: version/framework/compiler matrix |

## Where sources disagree — say so

| Topic | Disagreement | Rule here |
|---|---|---|
| manual memoization | pre-19 guidance is memo/`useMemo`/`useCallback` everywhere; the compiler makes them redundant [3] | compiler on → do not write them; compiler off → memo only where a profile shows a problem |
| `React.FC` | widely used in older code; `children` is no longer implicit in 18+ types | new code: plain function, explicit props; leave existing usage alone |
| Server Components | "RSC is the default" in Next App Router, irrelevant in a Vite SPA | follow the framework; do not introduce `"use client"` into a client-only app |
| global state | context vs Zustand vs Redux vs URL state | local first, then URL, then the lib the repo already has; context is not a state manager [1] |
| testing | RTL vs Playwright component tests | RTL for behaviour in jsdom; visual/interaction-heavy flows in a browser test |
| `useEffectEvent` | new (19.x), and it replaces the `ref`-of-latest-callback pattern | use it where the repo's React supports it; otherwise the same idea via a ref |

## LLM failure modes — the ones a reviewer deletes on sight

1. `useEffect(() => setX(compute(props)), [props])` — derived state in an effect. [1]
2. `useEffect` with a missing dependency, silenced by a comment instead of a restructure. [4]
3. `useMemo`/`useCallback` on every function and object in a compiler-enabled codebase. [3]
4. `key={index}` on a list that reorders or filters.
5. A component defined inside another component, remounting every parent render.
6. `props.items.push(x)` or `state.user.name = y`.
7. `useState` for something that is derivable from other state or props.
8. `document.getElementById` in a component instead of a `ref`.
9. `useEffect` fetching with no abort, no error state, and no loading state.
10. A single `Context` holding an object literal recreated each render, re-rendering every consumer.

## Review checklist

```
[ ] no effect whose whole body is setState(derived)
[ ] every effect has a real external system to synchronise with, and a cleanup
[ ] dependency arrays complete; no eslint-disable on exhaustive-deps
[ ] keys are stable ids; lists do not use index keys
[ ] render is pure: no mutation, no I/O, no Date.now/Math.random for output
[ ] state is minimal: anything derivable is computed
[ ] compiler on → no useMemo/useCallback/memo; compiler off → only profiled hotspots
[ ] refs for DOM, props for data; no forwardRef in new components
[ ] interactive elements are real buttons/links with labels and keyboard access
[ ] tests query by role/label, not by class or test-id
```

`references/_sections.md` indexes the rules; `_template.md` is the shape a new rule takes.
`scripts/check-snippets.mjs` type-checks and lints every example. `scripts/audit.sh <dir>` prints a
read-only project summary.

# environment — version, model, and toolchain

Three facts decide which advice applies: the React major, the rendering model, and whether the compiler
is on. Detect all three before answering anything.

## Detect

```bash
node -p "Object.entries(require('./package.json').dependencies||{}).filter(([k])=>k.startsWith('react'))"
npm view react version                       # 19.3.1 at the time of writing
npm view eslint-plugin-react-hooks version   # 7.1.1
node -p "require('./package.json').devDependencies?.['babel-plugin-react-compiler'] ?? 'compiler: off'"
ls next.config.* vite.config.* react-router.config.* 2>/dev/null
grep -rln '"use client"\|use server' src 2>/dev/null | head
```

## Version matrix [1][5]

| React | Has | Missing |
|---|---|---|
| **19.x** | `use`, actions (`useActionState`), `useOptimistic`, `useFormStatus`, ref as prop, `<Context value>`, `<Activity>`, compiler support | — |
| 18.x | `useSyncExternalStore`, `useTransition`, `useDeferredValue`, automatic batching, StrictMode double-invoke | `use`, actions, ref-as-prop, `useEffectEvent` |
| 17.x | hooks, no automatic batching outside events | everything above; compiler needs `react-compiler-runtime` |
| 16.x | — | upgrade; the effort pays for itself in tooling |

`@types/react` must match the `react` major. A 19 types package against React 18 produces errors that look
like your components are wrong.

## Rendering model

| Model | How to tell | What changes |
|---|---|---|
| **SPA** | `vite.config.*`, `createRoot` in `main.tsx` | everything is a client component; data fetching is yours |
| **App Router / RSC** | `next.config.*`, `app/` directory | server components by default; `"use client"` marks the boundary; data fetching in the server layer |
| **SSR (pages/router)** | `pages/`, `getServerSideProps`, `renderToString` | effects run only on the client; hydration mismatches are the main failure |
| **Static export** | `output: 'export'` | no server; no server functions |

Do not introduce `"use client"` into a client-only app, and do not add client state to a server component —
it will not compile, and the fix is architectural, not a directive.

## Compiler

| State | Consequence |
|---|---|
| not installed | `useMemo`/`useCallback`/`memo` are legitimate; measure before adding |
| installed | delete manual memoization; the Rules of React become preconditions (`compiler.md`) |
| installed + `recommended-latest` lints | 17 hook rules run, including purity and immutability |

Check `eslint-plugin-react-hooks` major: v7 ships the compiler-era lints, v5 shipped two rules. [4]

## Ecosystem, by job

| Job | Default | Notes |
|---|---|---|
| routing | the framework's router | do not add a second one |
| server data | framework loader/RSC, or `@tanstack/react-query` | never a raw `useEffect` fetch in a framework app |
| client state | `useState`/`useReducer` → URL → context → store | add a store when state outlives the tree, not before |
| forms | uncontrolled + actions (19), or the repo's form lib | controlled inputs per keystroke are a last resort |
| styling | whatever the repo uses | changes nothing about the rules in this skill |
| tests | RTL + Vitest (`testing.md`) | browser tests for interactions RTL cannot express |
| a11y lint | `eslint-plugin-jsx-a11y` recommended | catches the mechanical 20% |

## Danger signals to report rather than fix

- `@types/react` major different from `react` major.
- `eslint-plugin-react-hooks` at v4/v5 in a repo that has React 19 (silently missing the compiler lints).
- `react-hooks/exhaustive-deps` disabled by comment in more than a couple of files.
- A single `AppContext` holding auth + theme + cart + toasts.
- `useEffect` + `fetch` in a Next App Router project that also has a server data layer.
- `forwardRef` in new code on React 19.
- A `key={index}` in a list that has an id field.
- Tests that import `shallow` from enzyme.

Report with numbers ("11 `exhaustive-deps` disables across 6 files"), then ask before acting.

## Escape clause

- A library must support the oldest React its consumers use; that may be 17 for a long time.
- A marketing page or one-form app does not need a store, a router, or the compiler.
- React Native shares the component rules and none of the DOM rules (a11y, `dialog`, `ref` to elements).

## Version note

Versions quoted were checked against npm at the time of writing; the feature table is per the React 19
docs. Re-read `npm view react version` and the release notes rather than trusting this table beyond one
cycle. [1][4][5]

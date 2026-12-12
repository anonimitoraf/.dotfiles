# Rule index

Read `SKILL.md` first. This file is the map: which reference answers which question, in what order, and
where the ecosystem disagrees.

## Priority

| Pri | File | Impact | Question it answers |
|---|---|---|---|
| 1 | `effects.md` | CRITICAL | Does this need an effect at all, and if so which one? |
| 2 | `state.md` | CRITICAL | What state exists, what is derived, and where does it live? |
| 3 | `rendering.md` | CRITICAL | Is this component pure, and what does it cost to render? |
| 4 | `hooks.md` | HIGH | Rules of hooks, custom hooks, external stores, transitions |
| 5 | `compiler.md` | HIGH | What changes when the compiler is on? |
| 6 | `components.md` | HIGH | Props, composition, refs, boundaries, Suspense |
| 7 | `typescript.md` | MEDIUM | Props, refs, events, children, generics |
| 8 | `accessibility.md` | MEDIUM | Keyboard, labels, focus, ARIA |
| 9 | `testing.md` | MEDIUM | Queries, user-event, act, what not to test |
| 10 | `environment.md` | MEDIUM | Version and rendering-model matrix |

## Where the ecosystem disagrees

Recorded, not silently resolved. The rules this skill adopts are in `SKILL.md`.

| Topic | Disagreement |
|---|---|
| manual memoization | pre-19 advice vs the compiler [3] |
| `React.FC` | legacy code vs modern plain functions |
| Server Components | framework-dependent; not a universal default |
| context vs state library | context is a transport, not a store [1] |
| RTL vs browser tests | different layers, not competitors |
| `useEffectEvent` availability | React 19.2+ vs older |

## Code fences are executable

`scripts/check-snippets.mjs` compiles and lints every example:

| Fence | Requirement |
|---|---|
| ```` ```tsx right ```` | `tsc` passes, and `react-hooks` lints report nothing |
| ```` ```tsx wrong ```` | `react-hooks` reports at least one error |
| ```` ```tsx wrong rule=react-hooks/rules-of-hooks ```` | that exact rule fires |
| ```` ```tsx type-error ```` | `tsc` fails |
| ```` ```tsx ignore ```` | not checked (fragments, config, pseudo-code) |

The lint pass uses `eslint-plugin-react-hooks` `recommended-latest` with `@typescript-eslint/parser`;
the type pass uses the repo's pinned TypeScript with `--jsx react-jsx --strict`.

If a `right` example starts failing a new lint rule, that is the compiler telling you the skill has
gone stale — fix the example, not the rule.

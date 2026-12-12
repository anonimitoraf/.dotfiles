# compiler — memoization moved into the build

React Compiler is a build-time pass that inserts memoization automatically. `babel-plugin-react-compiler`
is at 1.0.0, works with React 17+ (best with 19), and is designed to need no configuration. [3]

What changes for a code reviewer: **manual `useMemo`/`useCallback`/`memo` stop being a performance tool
and become noise.** What does not change: the compiler cannot fix impure components, and it does not
replace profiling for algorithmic problems.

## Detect whether it is on

```bash
node -p "require('./package.json').devDependencies?.['babel-plugin-react-compiler'] ?? 'not installed'"
grep -rn "react-compiler\|babel-plugin-react-compiler" vite.config.* babel.config.* next.config.* 2>/dev/null
npm view eslint-plugin-react-hooks version   # v7+ ships the compiler lints
```

If the plugin is in the build, the compiler runs. If the linter is v7 with `recommended-latest`, the
compiler's rules are being enforced even when it is not.

## With the compiler on: delete the manual memo

```tsx anti
import { memo, useCallback, useMemo } from "react";

const Row = memo(function Row({ text }: { text: string }) {
  return <span>{text}</span>;
});

export function List({ items }: { items: string[] }) {
  const sorted = useMemo(() => [...items].sort(), [items]);
  const onPick = useCallback((s: string) => console.log(s), []);
  return (
    <ul>
      {sorted.map((s) => (
        <li key={s}>
          <button type="button" onClick={() => onPick(s)}>
            <Row text={s} />
          </button>
        </li>
      ))}
    </ul>
  );
}
```

```tsx right
function Row({ text }: { text: string }) {
  return <span>{text}</span>;
}

export function List({ items }: { items: string[] }) {
  const sorted = [...items].sort(); // the compiler memoizes this
  const onPick = (s: string) => console.log(s);
  return (
    <ul>
      {sorted.map((s) => (
        <li key={s}>
          <button type="button" onClick={() => onPick(s)}>
            <Row text={s} />
          </button>
        </li>
      ))}
    </ul>
  );
}
```

Two functions, same output, less code to keep correct. The `anti` version is not *wrong* — it is
redundant work for the reader, and with the compiler it can even defeat better memoization
(`react-hooks/preserve-manual-memoization` warns when existing memoization cannot be preserved). [4]

## The compiler does not make impure code safe

It may call your component more than once, in any order, and cache results. Impurity — mutating props,
reading the clock for output, writing module state in render — becomes visible in new ways. The rules in
`rendering.md` are not stylistic; they are preconditions for the compiler. [2][3]

That is why the hooks plugin ships `purity`, `globals`, `immutability`, `refs`, `set-state-in-render` and
friends alongside the compiler: the compiler is only as correct as what it is given. [4]

## Directives

| Directive | Effect |
|---|---|
| `"use memo"` | with `compilationMode: "annotation"`, compile only functions marked this way [3] |
| `"use no memo"` | skip this function even in `infer`/`all` mode — the escape hatch for code you have not fixed yet |

```tsx right
function ExpensiveChart({ points }: { points: number[] }) {
  "use no memo"; // third-party chart reads mutable refs in a way the compiler cannot model
  return <p>{points.length}</p>;
}

export function Dashboard({ points }: { points: number[] }) {
  return <ExpensiveChart points={points} />;
}
```

`compilationMode` values: `infer` (default), `annotation`, `syntax` (Flow only), `all`. Never `all` for a
mixed codebase — it compiles utilities too. [3]

## Adopting it incrementally

1. `npm i -D babel-plugin-react-compiler@latest`, add it **first** in the Babel plugin pipeline. [3]
2. Upgrade `eslint-plugin-react-hooks` to v7 and use `reactHooks.configs.flat.recommended` first — the
   stable rules. Move to `recommended-latest` once the codebase is clean, to get the compiler lints. [4]
3. Fix violations (purity, immutability, refs, static components) — these are real bugs the compiler would
   otherwise bake into cached output.
4. Use `gating` (or `compilationMode: "annotation"`) to enable it for one directory at a time, and measure
   with React DevTools' performance tracks before/after. [3]
5. Only after it is on everywhere: delete `useMemo`/`useCallback`/`memo`. Deleting them before that is a
   performance regression.

## What it does not do

| Claim | Reality |
|---|---|
| "the compiler fixes re-renders" | it memoizes; a wrong state shape still re-renders everything |
| "no need to think about deps" | `exhaustive-deps` still applies — effects are not memoization |
| "it compiles everything" | `infer` mode needs component/hook naming conventions; utilities are skipped [3] |
| "it replaces profiling" | it reduces wasted work; a slow algorithm stays slow |
| "it works on any code" | unsupported syntax bails out per-function (`react-hooks/unsupported-syntax`) [4] |

## Escape clause

- With the compiler **off** (React 17/18, or a repo that has not adopted it), `useMemo`/`useCallback`/`memo`
  remain legitimate — but only around something you measured.
- Libraries that must support both worlds keep `memo` as a documented boundary; say so in the README.
- `"use no memo"` is the correct move for a library that violates React's rules internally; annotate why.

## Version note

`babel-plugin-react-compiler` 1.0.0; `react-compiler-runtime` for React 17/18. `compilationMode` default
`infer`. `useEffectEvent`, `use`, actions: React 19.x. Hooks plugin v7 provides the lints. [3][4][5]

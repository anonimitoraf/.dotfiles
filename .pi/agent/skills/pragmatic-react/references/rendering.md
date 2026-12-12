# rendering — pure, keyed, and cheap

Two of the three bugs people blame on React are here: a render that is not pure, and a key that does not
identify anything.

## Render must be pure

A component's render may compute, but it may not: mutate anything it did not create, write to the DOM,
start a request, read the clock, or generate randomness for its output. React will call it more than
once (StrictMode does it twice in development on purpose) and may throw the result away. [2]

```tsx wrong rule=react-hooks/purity
export function Price({ amount }: { amount: number }) {
  const formatted = `${amount * (Math.random() * 0 + 1)}`; // randomness in render
  return <span>{formatted}</span>;
}
```

```tsx right
const formatter = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" });

export function Price({ amount }: { amount: number }) {
  return <span>{formatter.format(amount)}</span>; // module-level formatter, pure call
}
```

```tsx wrong rule=react-hooks/globals
let renders = 0;

export function CounterBadge({ n }: { n: number }) {
  renders += 1; // module state written during render
  return <span>{n} ({renders})</span>;
}
```

Enforcement: `react-hooks/purity` (randomness, clock, DOM reads in render) and `react-hooks/globals`
(writing module state in render) — both errors in hooks plugin v7. [4]

## Keys identify items — not positions

```tsx anti
import { useState } from "react";

export function TodoList({ todos }: { todos: { id: string; text: string }[] }) {
  return (
    <ul>
      {todos.map((todo, index) => (
        <li key={index}>
          <TodoRow text={todo.text} />
        </li>
      ))}
    </ul>
  );
}

function TodoRow({ text }: { text: string }) {
  const [draft, setDraft] = useState(text);
  return <input value={draft} onChange={(e) => setDraft(e.target.value)} />;
}
```

With index keys, deleting the first item makes React keep the first input's state for the second item's
text: the user's typing jumps to the wrong row. The bug is invisible until the list changes — and no lint
rule catches it, which is why it survives review.

```tsx right
import { useState } from "react";

function TodoRow({ text }: { text: string }) {
  const [draft, setDraft] = useState(text);
  return <input value={draft} onChange={(e) => setDraft(e.target.value)} />;
}

export function TodoList({ todos }: { todos: { id: string; text: string }[] }) {
  return (
    <ul>
      {todos.map((todo) => (
        <li key={todo.id}>
          <TodoRow text={todo.text} />
        </li>
      ))}
    </ul>
  );
}
```

Index keys are acceptable only for a list that never reorders, filters, or grows at the front — and
"never" is doing a lot of work in that sentence. [2]

## Conditional rendering: no `&&` with numbers

```tsx anti
export function Items({ items }: { items: { id: string }[] }) {
  return <div>{items.length && <span>{items.length}</span>}</div>;
}
```

`0 && <span/>` renders the number `0`. The classic production bug: a "0 items" leak in the UI. TypeScript
does not catch it (the expression is valid) and no lint rule does either — this one is human review.

```tsx right
export function Items({ items }: { items: { id: string }[] }) {
  return <div>{items.length > 0 ? <span>{items.length}</span> : null}</div>;
}
```

Use `&&` only when the left side is a boolean by type. For everything else, ternary or `count > 0`.

## Components defined inside components

```tsx wrong rule=react-hooks/static-components
import { useState } from "react";

export function Panel({ title }: { title: string }) {
  function Header() {
    return <h2>{title}</h2>; // new component identity every render → remount every render
  }
  const [open] = useState(true);
  return <div>{open && <Header />}</div>;
}
```

Every parent render creates a new `Header` function, so React unmounts and remounts the subtree: state
inside it is lost, effects re-run, DOM is rebuilt. Move it to module scope and pass props.

```tsx right
import { useState } from "react";

function Header({ title }: { title: string }) {
  return <h2>{title}</h2>;
}

export function Panel({ title }: { title: string }) {
  const [open] = useState(true);
  return <div>{open && <Header title={title} />}</div>;
}
```

Enforcement: `react-hooks/static-components` (error). [4]

## Cost: fewer renders vs cheaper renders

| Situation | Fix |
|---|---|
| big list re-rendering on each keystroke | `useDeferredValue` on the filter, or virtualise |
| state update that blocks typing | `useTransition` around the expensive update |
| expensive pure computation in render | extract, and let the compiler memoize (`useMemo` only without it) |
| context value recreated each render | pass primitives, or split contexts |
| whole page re-rendering on one input | move the state down to the input's parent |

```tsx right
import { useDeferredValue, useState } from "react";

export function Search({ rows }: { rows: string[] }) {
  const [query, setQuery] = useState("");
  const deferred = useDeferredValue(query);
  const visible = rows.filter((r) => r.includes(deferred));
  return (
    <div>
      <input value={query} onChange={(e) => setQuery(e.target.value)} />
      <p>{visible.length} matches</p>
    </div>
  );
}
```

`useDeferredValue` keeps the input responsive while the expensive list lags behind — the correct answer
to "typing feels laggy", and it does not require restructuring the data flow. [5]

## StrictMode is a test, not a bug

In development, `StrictMode` double-invokes render, effects and some callbacks. If that breaks your
component, the component was not pure or an effect had no cleanup. Do not remove `StrictMode`; fix the
component. Production does not double-invoke, which is exactly why the bug would otherwise reach users.

## Escape clause

- Imperative DOM work (measuring, focusing, animating) legitimately lives in a ref callback or an effect —
  that is what `useLayoutEffect` exists for (paint-blocking measurement).
- `flushSync` is for integrating a non-React library that must see the DOM synchronously; it is not a
  performance tool.
- A memo boundary around a genuinely expensive subtree is fine without the compiler; measure first.

## Version note

StrictMode double-invoke: React 18+. The render-purity lints: `eslint-plugin-react-hooks` v7, which the
compiler requires. `useDeferredValue`: React 18. [2][4][5]

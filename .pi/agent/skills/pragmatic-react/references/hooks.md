# hooks — rules, extraction, external stores

A hook is a function whose name starts with `use` and whose calls happen in the same order on every
render. That is the entire contract; everything else is consequences.

## The rules are mechanical, the failures are not

```tsx wrong rule=react-hooks/rules-of-hooks
import { useState } from "react";

export function Panel({ open }: { open: boolean }) {
  if (open) {
    const [seen, setSeen] = useState(false); // conditional hook
    return <button onClick={() => setSeen(true)}>{String(seen)}</button>;
  }
  return <p>closed</p>;
}
```

Hooks are stored by call order, not by name. A conditional hook desynchronises every hook after it: you
get "Rendered more hooks than during the previous render" or, worse, silently swapped state.

```tsx right
import { useState } from "react";

export function Panel({ open }: { open: boolean }) {
  const [seen, setSeen] = useState(false); // always called
  if (!open) return <p>closed</p>;
  return <button onClick={() => setSeen(true)}>{String(seen)}</button>;
}
```

Early returns come *after* all hooks. Same for loops, `&&`, and `try` blocks.

## Extract a hook when the logic has a name

```tsx right
import { useSyncExternalStore } from "react";

function subscribe(callback: () => void) {
  window.addEventListener("resize", callback);
  return () => window.removeEventListener("resize", callback);
}

export function useWindowWidth(): number {
  return useSyncExternalStore(
    subscribe,
    () => window.innerWidth,
    () => 1024,
  );
}

export function Layout() {
  const width = useWindowWidth();
  return <p>{width > 800 ? "wide" : "narrow"}</p>;
}
```

A custom hook is not a state manager; it is a named piece of stateful logic. If it returns one value and
has no state, it is a function — put it outside the component, not in a hook.

| Signal you need a custom hook | Signal you do not |
|---|---|
| the same three `useState` + handler lines appear twice | you want to "encapsulate" a single `useState` |
| the logic subscribes to something external | the logic is pure arithmetic |
| the effect has a non-obvious cleanup | the hook would be one line |

## External stores: `useSyncExternalStore`

State that lives outside React (a store, `localStorage`, `matchMedia`, a websocket) must be read through
`useSyncExternalStore`, not copied into `useState` from an effect. It gives you tearing-free reads and a
server snapshot.

```tsx wrong rule=react-hooks/set-state-in-effect
import { useEffect, useState } from "react";

export function useOnline() {
  const [online, setOnline] = useState(true);
  useEffect(() => {
    setOnline(navigator.onLine); // copies external state into React state, once, and drifts after
  }, []);
  return online;
}
```

```tsx right
import { useSyncExternalStore } from "react";

export function useOnline(): boolean {
  return useSyncExternalStore(
    (cb) => {
      window.addEventListener("online", cb);
      window.addEventListener("offline", cb);
      return () => {
        window.removeEventListener("online", cb);
        window.removeEventListener("offline", cb);
      };
    },
    () => navigator.onLine,
    () => true,
  );
}
```

## Refs: values that must not re-render, and DOM

```tsx right
import { useEffect, useRef } from "react";

export function AutoFocus() {
  const inputRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    inputRef.current?.focus();
  }, []);
  return <input ref={inputRef} />;
}
```

`useRef` for DOM nodes and for values whose change must *not* cause a render (a timer id, a socket, the
previous value). If the UI must reflect the change, it is state. Reading `.current` during render is a
lint error (`react-hooks/refs`) because the render is no longer pure. [4]

## Transitions and actions: React 19's answer to "loading feels janky"

```tsx right
import { useOptimistic, useTransition, useState } from "react";

export function LikeButton({ initial }: { initial: number }) {
  const [count, setCount] = useState(initial);
  const [optimistic, addOptimistic] = useOptimistic(count, (current, delta: number) => current + delta);
  const [pending, startTransition] = useTransition();

  function like() {
    startTransition(async () => {
      addOptimistic(1); // UI updates immediately, even while the request is in flight
      setCount((c) => c + 1);
    });
  }

  return (
    <button onClick={like} disabled={pending}>
      ♥ {optimistic}
    </button>
  );
}
```

`useTransition` marks an update as non-urgent so the input stays responsive; `useOptimistic` shows the
expected result before the server confirms it. `useActionState` is the form-shaped variant: it wraps an
async action and gives you `[state, formAction, pending]`.

`use()` (React 19) unwraps a promise or reads context conditionally; it suspends until the promise
resolves, so it needs a `<Suspense>` boundary above it.

## Escape clause

- A hook may read a ref during render if it is a *lazy initialisation* pattern guarded by a `null` check —
  the lint allows the shape it can prove safe.
- `useLayoutEffect` for measurement before paint; `useEffect` for everything else. In SSR, `useLayoutEffect`
  warns — that is why the rule of thumb is "effect unless you have measured a flash".
- Libraries that must run outside React (a store, an editor) legitimately own their own subscriptions;
  wrap them, do not reimplement them.

## Version note

`useSyncExternalStore`: React 18. `use`, `useOptimistic`, `useActionState`, `useEffectEvent`: React 19.x
(check the minor — `useEffectEvent` is the newest). `ref` as a prop: React 19. Lint ids:
`eslint-plugin-react-hooks` v7. [4][5]

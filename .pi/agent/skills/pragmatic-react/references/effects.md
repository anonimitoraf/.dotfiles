# effects — synchronisation, not "after render"

An effect is for **synchronising with a system outside React**: a DOM node you did not create, a
subscription, a network connection, an imperative library. If the code is computing a value, it belongs
in render; if it is reacting to a click, it belongs in the handler. [1]

## The decision, in order

| Question | If yes, use |
|---|---|
| Can I compute this from existing props/state? | compute during render — no effect |
| Is this a response to a user action? | event handler |
| Is this a response to a *prop change* that should reset state? | `key` on the component |
| Is this an external system that must stay in sync? | `useEffect` with a cleanup |
| Is this data fetching in a framework app? | the framework's loader / RSC / query library |
| Is this non-reactive logic inside an effect that needs the latest props? | `useEffectEvent` |

## Derived state does not need an effect

```tsx wrong rule=react-hooks/set-state-in-effect
import { useEffect, useState } from "react";

export function FullName({ first, last }: { first: string; last: string }) {
  const [full, setFull] = useState("");
  useEffect(() => {
    setFull(`${first} ${last}`);
  }, [first, last]);
  return <p>{full}</p>;
}
```

That renders twice, briefly shows the previous name, and needs a `setState` inside an effect whose only
job is arithmetic. [1]

```tsx right
export function FullName({ first, last }: { first: string; last: string }) {
  const full = `${first} ${last}`;
  return <p>{full}</p>;
}
```

Enforcement: `react-hooks/set-state-in-effect` (hooks plugin v7, error). [4]

## Resetting state on a prop change: change the `key`

```tsx wrong rule=react-hooks/set-state-in-effect
import { useEffect, useState } from "react";

export function ProfilePage({ userId }: { userId: string }) {
  const [comment, setComment] = useState("");
  useEffect(() => {
    setComment(""); // "reset when userId changes" — via an effect
  }, [userId]);
  return <textarea value={comment} onChange={(e) => setComment(e.target.value)} />;
}
```

```tsx right
import { useState } from "react";

function Profile({ userId }: { userId: string }) {
  const [comment, setComment] = useState("");
  void userId;
  return <textarea value={comment} onChange={(e) => setComment(e.target.value)} />;
}

export function ProfilePage({ userId }: { userId: string }) {
  return <Profile key={userId} userId={userId} />; // new key = new component = fresh state
}
```

`key` is React's built-in "reset this subtree" mechanism. An effect that clears state on a prop change is
re-implementing it, badly. [1]

## Event logic is not reactive

```tsx wrong rule=react-hooks/exhaustive-deps
import { useEffect, useState } from "react";

export function BuyButton({ productId }: { productId: string }) {
  const [count, setCount] = useState(0);
  useEffect(() => {
    if (count > 0) void fetch(`/api/buy?product=${productId}&n=${count}`, { method: "POST" });
  }, [count]); // missing productId, and the request runs on mount too
  return <button onClick={() => setCount((c) => c + 1)}>buy ({count})</button>;
}
```

A POST is a response to a click. Put it in the handler, where the deps question does not exist:

```tsx right
import { useState } from "react";

export function BuyButton({ productId }: { productId: string }) {
  const [count, setCount] = useState(0);
  const [pending, setPending] = useState(false);

  async function buy() {
    setPending(true);
    try {
      await fetch(`/api/buy?product=${productId}`, { method: "POST" });
      setCount((c) => c + 1);
    } finally {
      setPending(false);
    }
  }

  return (
    <button onClick={() => void buy()} disabled={pending}>
      buy ({count})
    </button>
  );
}
```

## A real effect: synchronise, then clean up

```tsx right
import { useEffect, useState } from "react";

export function OnlineStatus() {
  const [online, setOnline] = useState(navigator.onLine);
  useEffect(() => {
    const update = () => setOnline(navigator.onLine);
    window.addEventListener("online", update);
    window.addEventListener("offline", update);
    return () => {
      window.removeEventListener("online", update);
      window.removeEventListener("offline", update);
    };
  }, []);
  return <p>{online ? "online" : "offline"}</p>;
}
```

Three properties of a correct effect: it subscribes to something real, the dependency array is complete,
and the cleanup undoes exactly the setup. `StrictMode` runs setup → cleanup → setup in development
precisely to catch the missing cleanup. [1]

## Non-reactive logic: `useEffectEvent`

Reading the latest props inside an effect without adding them to the deps is the classic
`eslint-disable` situation. React 19 provides the supported form:

```tsx right
import { useEffect, useEffectEvent, useState } from "react";

export function Room({ roomId, theme }: { roomId: string; theme: string }) {
  const [messages, setMessages] = useState<string[]>([]);
  const onConnected = useEffectEvent(() => {
    setMessages((m) => [...m, `connected to ${roomId} in ${theme}`]);
  });
  useEffect(() => {
    const id = setInterval(() => onConnected(), 5_000);
    return () => clearInterval(id);
  }, []);
  return <ul>{messages.map((m) => <li key={m}>{m}</li>)}</ul>;
}
```

`useEffectEvent` is for values that are *not* reactive dependencies (theme should not reconnect the
socket). On a React without it, the fallback is a ref updated in an effect — and say why in a comment. [1]

## Fetching in an effect is the last resort

In a framework app, data belongs to the framework (loader, RSC, or a query library). If an effect really
is the only option, it needs all four of: an abort signal, a loading state, an error state, and a guard
against setting state after unmount.

```tsx right
import { useEffect, useState } from "react";

type State = { data?: { name: string }; error?: string };

export function UserCard({ id }: { id: string }) {
  const [state, setState] = useState<State>({});

  useEffect(() => {
    const controller = new AbortController();
    fetch(`/api/users/${id}`, { signal: controller.signal })
      .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
      .then((u: { name: string }) => setState({ data: u }))
      .catch((err: unknown) => {
        if (controller.signal.aborted) return;
        setState({ error: err instanceof Error ? err.message : "failed" });
      });
    return () => controller.abort();
  }, [id]);

  if (state.error) return <p role="alert">{state.error}</p>;
  if (!state.data) return <p>loading…</p>; // derived: no loading flag, no setState on entry
  return <p>{state.data.name}</p>;
}
```
Note what is missing: no synchronous `setState` on entry (the lint rejects it), no `loading` boolean to
keep in sync, and no "did it unmount" flag — the abort signal answers both.

## Escape clause

- Integrating a non-React library (map, chart, editor, player) is exactly what effects are for.
- A one-time "notify analytics" call may live in an effect if it genuinely must run after mount and
  must not re-run; wrap the dependency choice in a comment.
- Server Components have no effects at all — if the file has `useEffect`, it is a client component.

## Version note

`useEffectEvent`: React 19.2+ (check `react` version before using it). `key`-based reset: forever.
The `set-state-in-effect` / `no-deriving-state-in-effects` lints: `eslint-plugin-react-hooks` v7
(`recommended-latest`). [1][4]

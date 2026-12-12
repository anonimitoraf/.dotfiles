# state — the smallest thing that can be true

Every piece of state is a promise to keep it in sync with everything else. The cheapest state is the
state you did not add: most "state bugs" are a value stored twice.

## The test before adding `useState`

| Question | If yes |
|---|---|
| Can it be computed from existing props/state during render? | do not store it |
| Does it come from the URL (page, id, filter, tab)? | the router owns it |
| Does it come from the server? | a query cache, loader or RSC — not `useState` |
| Is it only read by one subtree? | keep it in the closest common parent, not higher |
| Does it survive a remount? | then it is not component state (context/store/URL) |
| Is it UI status derived from a request? | derive (`data === undefined` = loading) |

## Storing what can be derived

```tsx wrong rule=react-hooks/set-state-in-effect
import { useEffect, useState } from "react";

export function Cart({ items }: { items: { price: number; qty: number }[] }) {
  const [total, setTotal] = useState(0);
  useEffect(() => {
    setTotal(items.reduce((sum, i) => sum + i.price * i.qty, 0));
  }, [items]);
  return <p>{total}</p>;
}
```

```tsx right
export function Cart({ items }: { items: { price: number; qty: number }[] }) {
  const total = items.reduce((sum, i) => sum + i.price * i.qty, 0);
  return <p>{total}</p>;
}
```

Derived values are cheap because render is cheap; a stored copy is expensive because it can disagree. [1]

## Mirroring props into state

```tsx anti
import { useState } from "react";

export function SearchBox({ initialQuery }: { initialQuery: string }) {
  const [query, setQuery] = useState(initialQuery); // only reads initialQuery once — a fork in the truth
  return <input value={query} onChange={(e) => setQuery(e.target.value)} />;
}
```

Two legitimate shapes: **controlled** (the value lives in the parent, this component only reports
changes) or **keyed** (the component owns the value and is remounted when the seed changes).

```tsx right
import { useState } from "react";

function SearchInput({ seed }: { seed: string }) {
  const [query, setQuery] = useState(seed);
  return <input value={query} onChange={(e) => setQuery(e.target.value)} />;
}

export function SearchBox({ initialQuery }: { initialQuery: string }) {
  return <SearchInput key={initialQuery} seed={initialQuery} />;
}
```

## One object for fields that change together

```tsx anti
import { useState } from "react";

export function Form() {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // four states, sixteen combinations, several of them impossible
  return <p>{name}{email}{String(submitting)}{error}</p>;
}
```

```tsx right
import { useReducer } from "react";

type State =
  | { status: "editing"; name: string; email: string }
  | { status: "submitting"; name: string; email: string }
  | { status: "error"; message: string };

type Action =
  | { type: "edit"; field: "name" | "email"; value: string }
  | { type: "submit" }
  | { type: "fail"; message: string };

function reducer(state: State, action: Action): State {
  switch (action.type) {
    case "edit":
      return state.status === "editing" ? { ...state, [action.field]: action.value } : state;
    case "submit":
      return { status: "submitting", name: "", email: "" };
    case "fail":
      return { status: "error", message: action.message };
  }
}

export function Form() {
  const [state, dispatch] = useReducer(reducer, { status: "editing", name: "", email: "" });
  return (
    <form onSubmit={(e) => { e.preventDefault(); dispatch({ type: "submit" }); }}>
      <input
        value={state.status === "editing" ? state.name : ""}
        onChange={(e) => dispatch({ type: "edit", field: "name", value: e.target.value })}
      />
    </form>
  );
}
```

A discriminated union of states beats N booleans: impossible combinations stop existing. Same principle
as `pragmatic-typescript`'s data-modeling reference, one layer up.

## Immutability is not optional

```tsx wrong rule=react-hooks/immutability
export function UserCard({ user }: { user: { name: string } }) {
  user.name = "x"; // props are immutable: the parent never sees this, and memoization goes stale
  return <p>{user.name}</p>;
}
```

```tsx right
export function UserCard({ user }: { user: { name: string } }) {
  const display = user.name.toUpperCase();
  return <p>{display}</p>;
}
```

Enforcement: `react-hooks/immutability` (hooks plugin v7, error) catches property writes on props and on
values returned by hooks. Array mutation slips through the lint and is still wrong:

```tsx anti
export function Tags({ tags }: { tags: string[] }) {
  tags.push("new"); // no rule fires; the parent's array just changed underneath it
  return <p>{tags.join(",")}</p>;
}
```

```tsx right
export function Tags({ tags }: { tags: string[] }) {
  const next = [...tags, "new"];
  return <p>{next.join(",")}</p>;
}
```

## Context is transport, not a store

Context does one thing: it saves you from passing a prop through ten layers. It does not optimise
re-renders — a new `value` re-renders every consumer.

```tsx right
import { createContext, useContext, useState } from "react";

const ThemeContext = createContext<"light" | "dark">("light");

export function ThemeToggle() {
  const theme = useContext(ThemeContext);
  return <span>{theme}</span>;
}

export function App() {
  const [theme, setTheme] = useState<"light" | "dark">("light");
  return (
    <ThemeContext value={theme}>
      <button onClick={() => setTheme(theme === "light" ? "dark" : "light")}>toggle</button>
      <ThemeToggle />
    </ThemeContext>
  );
}
```

Rules that keep context cheap: split by update frequency (theme vs user vs cart), pass primitives where
possible, and put the state in the component that owns it rather than in the provider's parent.

## Escape clause

- `useState` for a genuinely independent toggle (a modal's open/closed) is correct. Not everything needs
  a union.
- A form may legitimately keep a draft object in one state; just make the transitions explicit.
- Optimistic UI (`useOptimistic`) intentionally stores a value that may disagree with the server for a
  moment — that is the feature, not a sync bug.

## Version note

`useReducer`, `useState`: forever. `<Context value>` (no `.Provider`): React 19. `useOptimistic`,
`useActionState`: React 19. The lints quoted are `eslint-plugin-react-hooks` v7. [1][4][5]

# typescript — props, refs, events, children

React's types are ordinary TypeScript; the traps are in three places: `children`, refs, and event
targets. Everything else follows `pragmatic-typescript`.

## Props: an interface, not `React.FC`

```tsx anti
import type { FC, ReactNode } from "react";

export const Badge: FC<{ label: string }> = ({ label }) => <span>{label}</span>;
```

`React.FC` adds no type safety, historically implied `children` whether you wanted it or not, and makes
generic components painful. A plain function with typed props is the current default.

```tsx right
import type { ReactNode } from "react";

interface BadgeProps {
  label: ReactNode;
  tone?: "neutral" | "danger";
}

export function Badge({ label, tone = "neutral" }: BadgeProps) {
  return <span data-tone={tone}>{label}</span>;
}
```

`ReactNode` for anything renderable (string, number, element, array, `null`); `JSX.Element` only when you
truly mean "exactly one element".

## Wrapping a DOM element: derive the props

```tsx right
import type { ComponentProps } from "react";

type ButtonProps = ComponentProps<"button"> & { variant?: "primary" | "ghost" };

export function Button({ variant = "primary", ...rest }: ButtonProps) {
  return <button type="button" data-variant={variant} {...rest} />;
}

export function Usage() {
  return <Button onClick={() => console.log("clicked")} aria-label="submit">
    submit
  </Button>;
}
```

`ComponentProps<"button">` carries `onClick`, `disabled`, `aria-*`, and the correct `ref` in React 19.
Hand-written prop interfaces for DOM wrappers drift from the platform. [8]

## Events: type the element, use `currentTarget`

```tsx anti
export function Search() {
  function onChange(e: any) {
    console.log(e.target.value); // `any`: neither tsc nor the hooks lints will catch this
  }
  return <input onChange={onChange} />;
}
```

```tsx right
import type { ChangeEvent, FormEvent } from "react";

export function Search({ onSearch }: { onSearch: (q: string) => void }) {
  function onChange(e: ChangeEvent<HTMLInputElement>) {
    onSearch(e.currentTarget.value);
  }
  function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
  }
  return (
    <form onSubmit={onSubmit}>
      <input onChange={onChange} aria-label="search" />
    </form>
  );
}
```

`e.currentTarget` is the element the handler is attached to and is correctly typed; `e.target` is
whatever was clicked (possibly a child node). Prefer `currentTarget`.

## Refs

```tsx right
import { useEffect, useRef } from "react";

export function Video({ src }: { src: string }) {
  const ref = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    void ref.current?.play();
  }, []);
  return <video ref={ref} src={src} muted playsInline />;
}
```

`useRef<HTMLVideoElement>(null)` — the type parameter is the element, the initial value is `null`, and
`.current` is `T | null`. Without the type parameter you get `MutableRefObject<undefined>` and a call-site
cast.

## Children

```tsx right
import type { ReactNode } from "react";

interface PanelProps {
  title: string;
  children: ReactNode;
  footer?: ReactNode;
}

export function Panel({ title, children, footer }: PanelProps) {
  return (
    <section>
      <h2>{title}</h2>
      {children}
      {footer}
    </section>
  );
}
```

`children: ReactNode` accepts everything React can render; `children: JSX.Element` rejects strings and
arrays and is the most common over-narrowing in review.

## Generic components

```tsx right
interface ListProps<T> {
  items: readonly T[];
  getKey: (item: T) => string;
  render: (item: T) => React.ReactNode;
}

export function List<T>({ items, getKey, render }: ListProps<T>) {
  return <ul>{items.map((item) => <li key={getKey(item)}>{render(item)}</li>)}</ul>;
}

export function Usage() {
  return <List items={[{ id: "a" }]} getKey={(i) => i.id} render={(i) => i.id} />;
}
```

Type parameters on components are fine — but a single-use generic is still a single-use generic
(`pragmatic-typescript`). If `T` appears once, the prop is `unknown` in disguise.

## Discriminated props

```tsx right
type AlertProps =
  | { tone: "error"; message: string; retry: () => void }
  | { tone: "info"; message: string };

export function Alert(props: AlertProps) {
  return (
    <p role={props.tone === "error" ? "alert" : "status"}>
      {props.message}
      {props.tone === "error" ? <button type="button" onClick={props.retry}>retry</button> : null}
    </p>
  );
}
```

Impossible combinations (`tone: "info"` with `retry`) stop type-checking. Rule: if a prop is only valid
for one variant, it belongs inside that variant.

## Escape clause

- Third-party components with `any` props: wrap them once in a typed adapter rather than casting at every
  call site.
- `@types/react` majors must match `react`; a mismatch produces errors that look like your code's fault.
- Class components need `readonly props` / `state` annotations; new code should not add one.

## Version note

`ComponentProps`, `ReactNode`: React 18 types onward. `ref` as a prop in `ComponentProps`: `@types/react`
19. `React.FC` implicit `children`: removed in React 18 types. [5][8]

# components — props in, events out, children for shape

A component's API is its props. Most React codebases that feel bad to work in feel bad because the props
are a bag of booleans and the composition is spelled out in conditionals.

## Narrow props beat boolean flags

```tsx anti
export function Button({ primary, danger, small, loading, children }: {
  primary?: boolean; danger?: boolean; small?: boolean; loading?: boolean; children: React.ReactNode;
}) {
  return <button disabled={loading}>{children}</button>;
}
```

Four booleans = 16 combinations, several meaningless (`primary` + `danger`?). Model the axis instead:

```tsx right
import type { ReactNode } from "react";

type Variant = "primary" | "danger" | "ghost";

export function Button({ variant = "primary", loading = false, children }: {
  variant?: Variant;
  loading?: boolean;
  children: ReactNode;
}) {
  return (
    <button data-variant={variant} disabled={loading}>
      {children}
    </button>
  );
}
```

Same principle as the state union in `state.md`: one field with a closed set of values, not N flags.

## Composition instead of prop drilling

```tsx anti
export function Card({ title, body, footerText, showFooter }: {
  title: string; body: string; footerText: string; showFooter: boolean;
}) {
  return (
    <section>
      <h2>{title}</h2>
      <p>{body}</p>
      {showFooter ? <footer>{footerText}</footer> : null}
    </section>
  );
}
```

Every new need (an icon in the title, a button in the footer) grows the prop list. Accept nodes instead:

```tsx right
import type { ReactNode } from "react";

export function Card({ title, children, footer }: {
  title: ReactNode;
  children: ReactNode;
  footer?: ReactNode;
}) {
  return (
    <section>
      <h2>{title}</h2>
      {children}
      {footer ? <footer>{footer}</footer> : null}
    </section>
  );
}

export function Usage() {
  return (
    <Card title={<span>Orders</span>} footer={<button type="button">export</button>}>
      <p>3 open</p>
    </Card>
  );
}
```

`children` and named node slots remove the whole class of "add a prop for that" changes. Prop drilling
beyond two levels is the signal: use composition first, context second, a store last.

## Refs: a prop in React 19

`forwardRef` is deprecated in React 19 — `ref` is an ordinary prop for function components. [5]

```tsx anti
import { forwardRef } from "react";

export const TextInput = forwardRef<HTMLInputElement, { placeholder: string }>(
  function TextInput({ placeholder }, ref) {
    return <input ref={ref} placeholder={placeholder} />;
  },
);
```

```tsx right
import type { Ref } from "react";

export function TextInput({ ref, placeholder }: { ref?: Ref<HTMLInputElement>; placeholder: string }) {
  return <input ref={ref} placeholder={placeholder} />;
}
```

Use `useImperativeHandle` when the parent needs *behaviour* (`.focus()`, `.scrollTo()`), not the DOM node
itself — it keeps the internals private.

## Error boundaries are still classes

There is no hook equivalent: a boundary is the only way to catch a render error, and it must be a class
(or a library that hides the class). [5]

```tsx right
import { Component, type ReactNode } from "react";

export class ErrorBoundary extends Component<{ children: ReactNode }, { error?: Error }> {
  state: { error?: Error } = {};
  static getDerivedStateFromError(error: Error) {
    return { error };
  }
  render() {
    if (this.state.error) return <p role="alert">Something went wrong: {this.state.error.message}</p>;
    return this.props.children;
  }
}
```

Rules: put a boundary around each route and around each independently-failing panel, not one at the app
root only; a boundary does not catch event-handler errors, async errors, or errors in itself.

## Suspense boundaries are UX, not plumbing

```tsx right
import { Suspense } from "react";

function Skeleton() {
  return <p aria-busy="true">loading…</p>;
}

export function Page({ children }: { children: React.ReactNode }) {
  return <Suspense fallback={<Skeleton />}>{children}</Suspense>;
}
```

A `fallback` that is a spinner the size of the page causes more layout shift than no fallback. Match the
skeleton to the final layout, and put boundaries where a partial page is still useful.

## Server vs client components

The boundary is a file-level directive, and it is the framework's decision, not this skill's:

| Need | Where it lives |
|---|---|
| data fetching on the server, secrets, DB access | server component |
| `useState`, effects, event handlers, browser APIs | client component (`"use client"`) |
| both | server component renders a client component, passing serialisable props |

A client component cannot import a server-only module, and props crossing the boundary must be
serialisable (no functions, no class instances). Details belong to the framework skill.

## Escape clause

- A design-system component may legitimately take a `className`, `style`, or `data-*` pass-through; type
  them explicitly rather than spreading `any`.
- Compound components (`<Tabs><Tabs.List/></Tabs>`) need context — that is the legitimate use.
- `forwardRef` stays in existing code until the surrounding package upgrades; do not churn a file just for
  the ref style.

## Version note

`ref` as a prop: React 19. `forwardRef` deprecated (works, warns in docs). `<Suspense>`: React 16.6+.
`useImperativeHandle`: forever. Server Components: React 19 + framework support. [1][5]

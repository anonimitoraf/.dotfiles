# testing — the user's behaviour, not the component's internals

A component test should survive a refactor that does not change behaviour. That single constraint
eliminates most of the ways React tests go wrong: no shallow rendering, no asserting on state, no querying
by class name. [6]

## Query priority

| Query | Use when |
|---|---|
| `getByRole('button', { name: /save/i })` | almost always — it is what assistive tech sees |
| `getByLabelText('Email')` | form fields |
| `getByPlaceholderText` / `getByText` | when there is no role/label to use |
| `getByTestId` | last resort: no accessible handle exists |

If `getByRole` cannot find it, the markup is inaccessible — fix the markup instead of adding a test id.

```tsx ignore
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { expect, test } from "vitest";
import { Counter } from "../src/Counter";

test("increments when the button is clicked", async () => {
  const user = userEvent.setup();
  render(<Counter />);

  await user.click(screen.getByRole("button", { name: /increment/i }));

  expect(screen.getByText("1")).toBeInTheDocument();
});
```

`userEvent` (not `fireEvent`) simulates the browser's real event sequence — focus, pointer, keyboard — and
with `setup()` it shares state across calls. `fireEvent` is for events `userEvent` cannot express. [6]

## Assert on what the user sees

```tsx ignore
// wrong: implementation detail — passes when the code is right, fails when it is renamed
expect(wrapper.state("open")).toBe(true);

// right: the visible outcome
expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
```

Three things to never assert on: internal state, hook call counts, and class names. They are all
guaranteed to change without any behaviour changing.

## `act` and async

`@testing-library/react` wraps interactions in `act` for you. What it cannot do is wait for effects that
resolve later — that needs an explicit wait:

```tsx ignore
await screen.findByRole("row", { name: /alice/i }); // waits, fails with a useful message
// or
await waitFor(() => expect(screen.getByText("saved")).toBeInTheDocument());
```

`findBy*` is preferable to `waitFor` + `getBy*`: it names what it is waiting for and fails faster. Never
assert immediately after an interaction that triggers a fetch.

## A test per behaviour, named as a behaviour

| Bad | Good |
|---|---|
| `renders correctly` | `shows the validation message when email is empty` |
| `handles click` | `submits the form once when Enter is pressed` |
| `state updates` | `keeps the typed value after a failed save` |

The name should describe a user-visible outcome, so a red test tells you what broke.

## Accessibility is testable

```tsx ignore
const user = userEvent.setup();
render(<Dialog title="Delete order">...);

await user.tab();
expect(screen.getByRole("button", { name: /close/i })).toHaveFocus();
```

Keyboard traversal and focus order catch the bugs that `jsx-a11y` cannot: a control that is present but
unreachable, a modal that lets focus escape, a form that cannot be submitted from the keyboard.

## What not to test

| Don't | Why |
|---|---|
| that `useEffect` ran | test the outcome (a subscription, a fetch result), not the mechanism |
| React's own rendering | the framework's tests already exist |
| a snapshot of a big tree | a diff nobody reads, and every styling change updates it |
| that a component re-rendered | that is the compiler's job now (`compiler.md`) |
| internals of a third-party component | test your wrapper's contract |

## Setup notes that prevent 90% of flake

- One `render` per test, `afterEach(cleanup)` (automatic in RTL's default setup).
- Fake timers only where time is the subject; otherwise `findBy*` with real timers.
- `jsdom` does not implement layout: assert on what is in the DOM, not on computed sizes.
- Every network call in a component test is mocked at the module boundary, not intercepted globally.
- `StrictMode` in the test wrapper catches impure components early (see `rendering.md`).

## Escape clause

- A visual regression suite (Playwright + snapshots) legitimately tests pixels; RTL does not.
- Pure functions extracted from components are better tested directly — no render at all.
- Storybook-driven tests may assert on stories rather than rendering components by hand.

## Version note

`@testing-library/react` 16.x requires React 18+ and pairs with `@testing-library/user-event` 14.x;
`jest-dom` 6+/8 for the matchers. Query priority is stable across versions. [6]

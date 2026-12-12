# accessibility — semantics first, ARIA last

Almost every accessibility bug is a `<div>` pretending to be a control. The fix is almost never an ARIA
attribute: it is the element that already behaves correctly with a keyboard, a screen reader and a form.

## Use the element

```tsx wrong rule=jsx-a11y/click-events-have-key-events
export function SaveButton({ onSave }: { onSave: () => void }) {
  return (
    <div onClick={onSave} className="btn">
      save
    </div>
  );
}
```

A `div` is not focusable, has no role, does not respond to Enter or Space, and no amount of
`role="button"` gives it the behaviour of a `<button>` (form submission, disabled semantics, focus ring).

```tsx right
export function SaveButton({ onSave }: { onSave: () => void }) {
  return (
    <button type="button" onClick={onSave}>
      save
    </button>
  );
}
```

| Need | Element | Not |
|---|---|---|
| action | `<button type="button">` | `<div onClick>` |
| navigation | `<a href="…">` | `<span onClick>` (or `<a>` without `href`) |
| form field | `<label htmlFor>` + `<input id>` | `placeholder` as the label |
| grouping | `<fieldset><legend>` | a styled `<div>` with a heading |
| toggle | `<input type="checkbox">` / `<button aria-pressed>` | a `<div>` with class `active` |

Enforcement: `jsx-a11y/click-events-have-key-events`, `jsx-a11y/no-static-element-interactions`,
`jsx-a11y/anchor-is-valid`, `jsx-a11y/alt-text` are in the recommended config; add
`jsx-a11y/label-has-associated-control` explicitly, it is not. [7]

## Label every control

```tsx anti
export function EmailField() {
  return <input type="email" placeholder="Email" />;
}
```

```tsx right
export function EmailField() {
  return (
    <div>
      <label htmlFor="email">Email</label>
      <input id="email" type="email" autoComplete="email" />
    </div>
  );
}
```

A placeholder disappears on focus, is not a label for assistive tech, and fails contrast in most designs.
`jsx-a11y`'s recommended config does not catch it either — `label-has-associated-control` has to be enabled
explicitly — so this one is review.
For an icon-only button, `aria-label` is correct — but the button must still be a `<button>`.

## `alt` is a sentence about the image, or empty

```tsx right
export function Avatar({ src, name }: { src: string; name: string }) {
  return <img src={src} alt={name} width={32} height={32} />;
}

export function Decorative() {
  return <img src="/divider.svg" alt="" role="presentation" />;
}
```

`alt=""` for decoration (it makes screen readers skip it); the name for a meaningful image; never
`alt="image"` or `alt="logo"` filler. Missing `alt` is a lint error (`jsx-a11y/alt-text`). [7]

## Focus management is part of the feature

| Interaction | Requirement |
|---|---|
| modal opens | focus moves into it, `Escape` closes it, focus returns to the trigger |
| route changes | focus moves to the new heading; announce the change |
| error appears | focus or announce (`role="alert"` on the message) |
| list reorders | do not steal focus; the item keeps its identity via a stable `key` |
| disabled action | `disabled` on the button, or `aria-disabled` if it must stay focusable |

```tsx right
import { useEffect, useRef, useState } from "react";

export function Dialog({ title, children }: { title: string; children: React.ReactNode }) {
  const [open, setOpen] = useState(true);
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (open && !el.open) el.showModal();
    if (!open && el.open) el.close();
  }, [open]);

  return (
    <dialog ref={ref} aria-labelledby="dialog-title" onClose={() => setOpen(false)}>
      <h2 id="dialog-title">{title}</h2>
      {children}
      <button type="button" onClick={() => setOpen(false)}>
        close
      </button>
    </dialog>
  );
}
```

`<dialog>` + `showModal()` gives focus trapping, `Escape`, and the inert background for free. Rebuilding
that from a `<div>` is where most "accessible modal" libraries come from.

## Contrast and motion

These are not lint-checkable and are still requirements: text contrast 4.5:1 (3:1 for large text),
focus indicators that are visible against both themes, and honouring `prefers-reduced-motion` for
anything that moves more than a little.

## Testing it

Screen-reader behaviour is a manual check; keyboard behaviour is testable with
`@testing-library/user-event`: `user.tab()` through the page, `user.keyboard("{Enter}")` on each control,
and `getByRole` queries (if the role is missing, the markup is wrong). See `testing.md`.

## Escape clause

- A deliberately non-interactive element with a click handler for analytics may stay a `div` — with
  `role="presentation"` and no keyboard affordance, and it must not be the only way to do anything.
- Third-party widgets (editors, maps) own their a11y; the wrapper's job is the label and the focus ring.
- Canvas/WebGL content needs a text alternative, not ARIA on thousands of nodes.

## Version note

`<dialog>`: supported in all current browsers; `showModal()` semantics are stable. The `jsx-a11y` rules
quoted are from `eslint-plugin-jsx-a11y` 6.x recommended config. [7]

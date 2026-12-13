/**
 * Paced Playwright — the evidence harness runs at human speed.
 *
 * Copy into the repo's `.pi/pragmatic-loop-engineering/evidence/lib/pacing.ts` and import `test` and
 * `expect` from it instead of from `@playwright/test`:
 *
 *   import { test, expect } from './lib/pacing';
 *
 * Why: a recording is the artifact a human watches. A suite that clicks and types at machine speed
 * produces a video that is a blur, and it hides exactly the thing the evidence is for — whether the
 * page *looked* right on the way to the assertion. Pacing also turns a latent race into a visible
 * one instead of letting a fast click paper over it.
 *
 * Knobs, so a run that needs to be quick can be:
 *
 *   PL_PACE_CLICK_MS   pause around every click, press, hover, select (default 1000)
 *   PL_PACE_TYPE_MS    delay between keystrokes when a field is filled (default 250)
 *   PL_PACE=off        no pacing at all
 *
 * `fill()` becomes `focus → select-all → delete → type each character`, because a real fill has no
 * keystrokes to delay. It is slower by design: a 280-character description takes ~70s at 250ms.
 * The Playwright config has to match — 180s per test, 20s per action — or pacing turns the suite
 * into a timeout generator, and a flaky harness is a harness nobody trusts.
 */
import { test as base, expect } from '@playwright/test';
import type { Locator, Page } from '@playwright/test';

const CLICK_MS = Number(process.env.PL_PACE_CLICK_MS ?? 1_000);
const TYPE_MS = Number(process.env.PL_PACE_TYPE_MS ?? 250);
const ENABLED = (process.env.PL_PACE ?? 'on') !== 'off' && CLICK_MS + TYPE_MS > 0;

/** Discrete gestures: pause on both sides of each one. */
const GESTURES = [
  'click',
  'dblclick',
  'tap',
  'check',
  'uncheck',
  'selectOption',
  'hover',
  'press',
  'focus',
  'blur',
  'scrollIntoViewIfNeeded',
  'setInputFiles',
  'dragTo',
  'type',
] as const;

/** The Locator prototype the page hands out, so every `page.getByRole(...)` inherits the patch. */
function locatorProto(page: Page): Record<string, unknown> {
  return Object.getPrototypeOf(page.locator('body')) as Record<string, unknown>;
}

export function pacePage(page: Page): void {
  if (!ENABLED) return;
  const proto = locatorProto(page);
  const original = new Map<string, (...args: unknown[]) => Promise<unknown>>();

  for (const name of [...GESTURES, 'fill', 'pressSequentially'] as const) {
    const fn = proto[name];
    if (typeof fn === 'function') {
      original.set(name, fn as (...args: unknown[]) => Promise<unknown>);
    }
  }
  const call = (name: string, self: unknown, args: unknown[]) => {
    const fn = original.get(name);
    if (!fn) throw new Error(`pacing: Locator.${name} is not available in this Playwright version`);
    return fn.apply(self, args);
  };

  for (const name of GESTURES) {
    if (!original.has(name)) continue;
    proto[name] = async function paced(this: Locator, ...args: unknown[]) {
      await this.page().waitForTimeout(CLICK_MS);
      try {
        return await call(name, this, args);
      } finally {
        await this.page().waitForTimeout(CLICK_MS);
      }
    };
  }

  // Typing is charged per character and nothing else, so `fill` of a long value is predictable:
  // ~2 × TYPE_MS around it plus one TYPE_MS per character.
  proto.fill = async function pacedFill(this: Locator, value: string) {
    await call('focus', this, []);
    await call('press', this, ['ControlOrMeta+a']).catch(() => undefined);
    await call('press', this, ['Backspace']).catch(() => undefined);
    await this.page().waitForTimeout(TYPE_MS);
    if (value !== '') await call('pressSequentially', this, [value, { delay: TYPE_MS }]);
  };

  if (original.has('pressSequentially')) {
    proto.pressSequentially = async function pacedType(this: Locator, value: string) {
      await this.page().waitForTimeout(TYPE_MS);
      return call('pressSequentially', this, [value, { delay: TYPE_MS }]);
    };
  }
}

/** A `test` that paces every page it hands to a spec, so specs keep writing plain Playwright. */
export const test = base.extend({
  page: async ({ page }, use) => {
    pacePage(page);
    await use(page);
  },
});

export { expect };

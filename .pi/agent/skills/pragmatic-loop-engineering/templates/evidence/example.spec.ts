/**
 * Playwright evidence capture. Copy into the repo's .pi/pragmatic-loop-engineering/evidence/ and adapt the
 * navigation + assertions to the DoD row. One test per DoD row.
 *
 * Determinism is the whole point — the human compares today's artifact to last week's:
 *   - fixed viewport and device scale
 *   - animations and transitions disabled, caret hidden
 *   - fixed timezone and locale
 *   - seeded data, never "whatever was in the dev database"
 *   - every artifact lands in $PL_OUT_DIR, which is emptied before each run
 *
 * Environment:
 *   PL_OUT_DIR   artifact directory (.pi/pragmatic-loop-engineering/runs/<sha>)
 *   PL_ROW       DoD row id, e.g. D1
 *   PL_BASE_URL  app under test
 *
 * Writes: <row>.png, <row>.dom.txt, and one status.tsv line when run through run.sh.
 */
import { test, expect, type Page } from "@playwright/test";
import { appendFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const OUT = process.env.PL_OUT_DIR ?? ".";
const ROW = process.env.PL_ROW ?? "D?";
const BASE = process.env.PL_BASE_URL ?? "http://127.0.0.1:3000";

function report(verdict: "PASS" | "FAIL", detail = "") {
  const line = `${ROW}\t${verdict}${detail ? `\t${detail}` : ""}\n`;
  appendFileSync(join(OUT, "status.tsv"), line);
}

test.use({
  viewport: { width: 1280, height: 800 },
  deviceScaleFactor: 2,
  locale: "en-US",
  timezoneId: "UTC",
  colorScheme: "light",
  reducedMotion: "reduce",
});

const FREEZE = `
*, *::before, *::after {
  animation-duration: 0s !important;
  animation-delay: 0s !important;
  transition-duration: 0s !important;
  transition-delay: 0s !important;
  caret-color: transparent !important;
  scroll-behavior: auto !important;
}`;

/** Screenshot + a text dump of the same screen. The dump is what makes it checkable. */
async function capture(page: Page, name: string) {
  await page.addStyleTag({ content: FREEZE }).catch(() => {});
  await page.waitForLoadState("networkidle").catch(() => {});
  await page.screenshot({ path: join(OUT, `${name}.png`), fullPage: true });
  writeFileSync(join(OUT, `${name}.dom.txt`), await page.locator("body").innerText());
}

test(`${ROW} — signup`, async ({ page }) => {
  try {
    await page.goto(`${BASE}/signup`, { waitUntil: "domcontentloaded" });

    await page.getByLabel(/email/i).fill("evidence+1@example.test");
    await page.getByLabel(/password/i).fill("correct horse battery staple");
    await page.getByRole("button", { name: /sign ?up/i }).click();

    // Assert on what the human will see, not on internals.
    await expect(page.getByText(/welcome|check your email/i)).toBeVisible({ timeout: 10_000 });
    await capture(page, ROW);

    report("PASS");
  } catch (err) {
    await capture(page, `${ROW}-failed`).catch(() => {});
    report("FAIL", String(err).split("\n")[0].slice(0, 200));
    throw err;
  }
});

test(`${ROW} — bad email is rejected`, async ({ page }) => {
  try {
    await page.goto(`${BASE}/signup`, { waitUntil: "domcontentloaded" });

    await page.getByLabel(/email/i).fill("not-an-email");
    await page.getByLabel(/password/i).fill("correct horse battery staple");
    await page.getByRole("button", { name: /sign ?up/i }).click();

    // Failure paths are DoD rows too — they catch the bugs the happy path hides.
    await expect(page.getByText(/valid email|invalid email/i)).toBeVisible({ timeout: 10_000 });
    await capture(page, `${ROW}-bad`);

    report("PASS");
  } catch (err) {
    await capture(page, `${ROW}-bad-failed`).catch(() => {});
    report("FAIL", String(err).split("\n")[0].slice(0, 200));
    throw err;
  }
});

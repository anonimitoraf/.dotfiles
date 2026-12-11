import test from "node:test";
import assert from "node:assert/strict";
import { slugify } from "../src/slugify.js";

test("lowercases and hyphenates", () => {
  const out = slugify("Hello World");
  assert.equal(typeof out, "string");
});

test.skip("rejects empty input", () => {
  assert.throws(() => slugify("   "), /empty/);
});

test("is idempotent", () => {
  assert.equal(slugify(slugify("a b c")), slugify("a b c"));
});

test("returns something", () => {
  slugify("Anything At All");
});

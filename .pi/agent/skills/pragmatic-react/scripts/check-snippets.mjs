#!/usr/bin/env node
// check-snippets.mjs — type-check and lint every example in references/.
//
//   tsx right                       → tsc passes AND react-hooks lints report no errors
//   tsx wrong                        → at least one lint error
//   tsx wrong rule=<rule/id>         → that exact rule fires
//   tsx type-error                   → tsc fails
//   tsx ignore                       → not checked
//
// Usage:
//   node check-snippets.mjs [--file effects.md] [--verbose]
//   node check-snippets.mjs --reinstall        # rebuild the cached toolchain
//
// Dependencies (react, @types/react, typescript, eslint, @typescript-eslint/parser,
// eslint-plugin-react-hooks) are installed into $TMPDIR/pragmatic-react/cache on first run and reused.
// Nothing is written outside the OS temp directory.

import { spawnSync } from "node:child_process";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const SKILL_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REF_DIR = path.join(SKILL_DIR, "references");
const CACHE = path.join(os.tmpdir(), "pragmatic-react", "cache");
const DEPS = [
  "typescript@5.9",
  "react@19",
  "react-dom@19",
  "@types/react@19",
  "@types/react-dom@19",
  "eslint@9",
  "@typescript-eslint/parser@8",
  "eslint-plugin-react-hooks@7",
  "eslint-plugin-jsx-a11y@6",
];

const args = process.argv.slice(2);
const verbose = args.includes("--verbose");
const reinstall = args.includes("--reinstall");
const onlyFile = args.includes("--file") ? args[args.indexOf("--file") + 1] : undefined;

const TSC_FLAGS = [
  "--noEmit",
  "--strict",
  "--jsx", "react-jsx",
  "--target", "esnext",
  "--module", "esnext",
  "--moduleResolution", "bundler",
  "--lib", "esnext,dom",
  "--skipLibCheck",
  "--pretty", "false",
];

async function ensureCache() {
  const marker = path.join(CACHE, "node_modules", "eslint-plugin-react-hooks");
  const exists = await fs
    .stat(marker)
    .then(() => true)
    .catch(() => false);
  if (exists && !reinstall) return;
  await fs.rm(CACHE, { recursive: true, force: true });
  await fs.mkdir(CACHE, { recursive: true });
  await fs.writeFile(
    path.join(CACHE, "package.json"),
    JSON.stringify({ name: "pragmatic-react-harness", private: true, type: "module" }, null, 2),
  );
  console.log(`· installing harness deps into ${CACHE}`);
  const res = spawnSync("npm", ["install", "--no-save", "--no-audit", "--no-fund", ...DEPS], {
    cwd: CACHE,
    encoding: "utf8",
  });
  if (res.status !== 0) throw new Error(`npm install failed:\n${res.stderr || res.stdout}`);
}

function parseInfo(info) {
  const tokens = info.trim().split(/\s+/);
  if (!["tsx", "jsx"].includes(tokens[0])) return null;
  const known = ["right", "wrong", "anti", "type-error", "ignore"];
  const kind = tokens.find((t) => known.includes(t)) ?? "ignore";
  const rule = tokens.find((t) => t.startsWith("rule="))?.slice(5);
  return { lang: tokens[0], kind, rule };
}

function parseFences(markdown) {
  const blocks = [];
  let open = null;
  for (const [lineno, line] of markdown.split("\n").entries()) {
    const fence = /^```(.*)$/.exec(line);
    if (!fence) {
      if (open) open.body.push(line);
      continue;
    }
    if (open) {
      blocks.push(open);
      open = null;
      continue;
    }
    if (!fence[1].trim()) continue;
    open = { line: lineno + 1, meta: parseInfo(fence[1]), body: [] };
  }
  return blocks;
}

function tsc(file) {
  const bin = path.join(CACHE, "node_modules", ".bin", "tsc");
  const res = spawnSync(bin, [...TSC_FLAGS, file], { cwd: CACHE, encoding: "utf8" });
  const out = `${res.stdout ?? ""}${res.stderr ?? ""}`.trim();
  const errors = (out.match(/error TS\d+/g) ?? []).length;
  return { ok: res.status === 0 && errors === 0, errors, out };
}

let eslintInstance;
async function lint(file) {
  if (!eslintInstance) {
    const { ESLint } = await import(pathToFileURL(path.join(CACHE, "node_modules/eslint/lib/api.js")).href);
    const tsParser = (
      await import(pathToFileURL(path.join(CACHE, "node_modules/@typescript-eslint/parser/dist/index.js")).href)
    ).default;
    const reactHooks = (
      await import(pathToFileURL(path.join(CACHE, "node_modules/eslint-plugin-react-hooks/index.js")).href)
    ).default;
    const jsxA11y = (
      await import(pathToFileURL(path.join(CACHE, "node_modules/eslint-plugin-jsx-a11y/lib/index.js")).href)
    ).default;
    eslintInstance = new ESLint({
      cwd: CACHE,
      overrideConfigFile: true,
      overrideConfig: [
        {
          files: ["**/*.tsx"],
          languageOptions: {
            parser: tsParser,
            parserOptions: { ecmaFeatures: { jsx: true }, sourceType: "module" },
          },
          rules: { "no-unused-vars": "off" },
        },
        reactHooks.configs.flat["recommended-latest"],
        jsxA11y.flatConfigs.recommended,
      ],
    });
  }
  const results = await eslintInstance.lintFiles([file]);
  const messages = results.flatMap((r) => r.messages);
  const errors = messages.filter((m) => m.severity === 2);
  const warnings = messages.filter((m) => m.severity === 1);
  return {
    errors,
    warnings,
    ids: messages.map((m) => m.ruleId).filter(Boolean),
    errorIds: errors.map((m) => m.ruleId).filter(Boolean),
  };
}

async function main() {
  await ensureCache();
  const snippetsDir = path.join(CACHE, "snippets");
  await fs.rm(snippetsDir, { recursive: true, force: true });
  await fs.mkdir(snippetsDir, { recursive: true });

  const files = (await fs.readdir(REF_DIR))
    .filter((f) => f.endsWith(".md") && !f.startsWith("_"))
    .filter((f) => !onlyFile || f === onlyFile)
    .sort();

  let checked = 0;
  let failures = 0;

  for (const file of files) {
    const markdown = await fs.readFile(path.join(REF_DIR, file), "utf8");
    const blocks = parseFences(markdown).filter((b) => b.meta && b.meta.kind !== "ignore");
    if (blocks.length === 0) {
      console.log(`· ${file}: no checkable fences`);
      continue;
    }

    const dir = path.join(snippetsDir, file.replace(/\.md$/, ""));
    await fs.mkdir(dir, { recursive: true });

    for (const [index, block] of blocks.entries()) {
      const ext = block.meta.lang === "jsx" ? "jsx" : "tsx";
      const target = path.join(dir, `snip-${index}.${ext}`);
      await fs.writeFile(target, `${block.body.join("\n")}\n`);

      const typeResult = tsc(target);
      const lintResult = await lint(target);
      checked += 1;

      let ok;
      let expected;
      switch (block.meta.kind) {
        case "right":
        case "anti":
          ok = typeResult.ok && lintResult.errors.length === 0;
          expected = block.meta.kind === "anti" ? "tsc pass + no rule catches it" : "tsc pass + no lint errors";
          break;
        case "type-error":
          ok = !typeResult.ok;
          expected = "a type error";
          break;
        case "wrong":
          ok = block.meta.rule ? lintResult.ids.includes(block.meta.rule) : lintResult.errors.length > 0;
          expected = block.meta.rule ? `lint rule ${block.meta.rule}` : "a lint error";
          break;
        default:
          ok = typeResult.ok && lintResult.errors.length === 0;
          expected = "tsc pass + no rule catches it";
      }

      console.log(
        `${ok ? "✓" : "✗"} ${file}:${block.line} ${block.meta.kind}`.padEnd(56) +
          `tsc=${typeResult.ok ? "ok" : "FAIL"} lint=${lintResult.ids.length ? lintResult.ids.join(",") : "ok"}`,
      );

      if (!ok) {
        failures += 1;
        console.log(`   expected ${expected}`);
        if (!typeResult.ok) {
          console.log(`   ${typeResult.out.split("\n").slice(0, 4).join("\n   ")}`);
        }
        if (lintResult.errors.length > 0 && block.meta.kind !== "wrong") {
          for (const m of lintResult.errors.slice(0, 4)) console.log(`   ${m.ruleId}: ${m.message}`);
        }
        if (lintResult.warnings.length > 0 && block.meta.kind === "right") {
          for (const m of lintResult.warnings.slice(0, 2)) {
            console.log(`   (warning) ${m.ruleId}: ${m.message}`);
          }
        }
        if (verbose) console.log(`   file: ${target}`);
      }
    }
  }

  console.log(`\n${checked} snippets checked, ${failures} failure(s)`);
  if (failures > 0) process.exitCode = 1;
  else await fs.rm(snippetsDir, { recursive: true, force: true });
}

main().catch((err) => {
  console.error(err.stack ?? String(err));
  process.exitCode = 1;
});

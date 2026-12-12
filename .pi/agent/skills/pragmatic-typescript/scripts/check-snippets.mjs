#!/usr/bin/env node
// check-snippets.mjs — compile every code example in references/ and hold the book to its claims.
//
//   ts right  → must compile
//   ts wrong  → must fail
//   ts anti   → must compile (the banned pattern: tsc will not save you)
//   ts ignore → not compiled (fragments, config, pseudo-code)
//
// Optional version gates: ```ts right min=5.0```  ```ts wrong max=5.9```
//
// Usage:
//   node check-snippets.mjs                    # all references, TS 5.9 + TS 7
//   node check-snippets.mjs --file safety.md   # one file
//   node check-snippets.mjs --fixtures         # archetype fixtures only
//   node check-snippets.mjs --reinstall        # drop the cached compilers first
//
// Compilers are installed into $TMPDIR/pragmatic-typescript/tsc-cache and reused. Nothing is written
// outside the OS temp directory. Exits non-zero if any expectation is violated.

import { spawn, spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SKILL_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REF_DIR = path.join(SKILL_DIR, "references");
const CACHE = path.join(os.tmpdir(), "pragmatic-typescript", "tsc-cache");
const WORK = path.join(os.tmpdir(), "pragmatic-typescript", "snippets");

const VERSIONS = [
  { label: "5.9", spec: "typescript@5.9" },
  { label: "7", spec: "typescript@7" },
];

const TSC_FLAGS = [
  "--noEmit",
  "--strict",
  "--target", "esnext",
  "--module", "esnext",
  "--moduleResolution", "bundler",
  "--lib", "esnext,dom",
  "--erasableSyntaxOnly",
  "--noUncheckedIndexedAccess",
  "--noImplicitOverride",
  "--noFallthroughCasesInSwitch",
  "--skipLibCheck",
  "--pretty", "false",
];

const args = process.argv.slice(2);
const flag = (name) => args.includes(name);
const value = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};

async function ensureCompiler(spec, { reinstall = false } = {}) {
  const dir = path.join(CACHE, spec.replace(/[^a-z0-9.]/gi, "_"));
  const bin = path.join(dir, "node_modules", ".bin", "tsc");
  if (reinstall) await fs.rm(dir, { recursive: true, force: true });
  if (existsSync(bin)) return bin;

  console.log(`· installing ${spec} into ${dir}`);
  await fs.mkdir(dir, { recursive: true });
  const res = spawnSync(
    "npm",
    ["install", "--prefix", dir, "--no-save", "--no-audit", "--no-fund", spec],
    { encoding: "utf8" },
  );
  if (res.status !== 0) {
    throw new Error(`npm install ${spec} failed:\n${res.stderr || res.stdout}`);
  }
  if (!existsSync(bin)) throw new Error(`no tsc binary after installing ${spec}`);
  return bin;
}

// ---------------------------------------------------------------- fence parsing

function parseFences(markdown) {
  const blocks = [];
  const lines = markdown.split("\n");
  let open = null;

  for (const [lineno, line] of lines.entries()) {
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
    const info = fence[1].trim();
    if (!info) {
      // bare ``` closing a block we never opened: ignore
      continue;
    }
    open = { info, body: [], line: lineno + 1, meta: parseInfo(info) };
  }
  return blocks;
}

function parseInfo(info) {
  const tokens = info.split(/\s+/);
  if (!/^(ts|tsx|typescript)$/.test(tokens[0])) return null;
  const kind = tokens.find((t) => ["right", "wrong", "anti", "ignore"].includes(t));
  const min = /^min=([\d.]+)$/.exec(tokens.find((t) => t.startsWith("min=")) ?? "");
  const max = /^max=([\d.]+)$/.exec(tokens.find((t) => t.startsWith("max=")) ?? "");
  return {
    kind: kind ?? "ignore",
    min: min ? Number(min[1]) : undefined,
    max: max ? Number(max[1]) : undefined,
    lang: tokens[0] === "tsx" ? "tsx" : "ts",
  };
}

const meets = (version, min, max) =>
  (min === undefined || version >= min) && (max === undefined || version <= max);

// ---------------------------------------------------------------- compile

function compile(bin, file) {
  return new Promise((resolve) => {
    const child = spawn(bin, [...TSC_FLAGS, file], { encoding: "utf8" });
    let out = "";
    child.stdout.on("data", (d) => (out += d));
    child.stderr.on("data", (d) => (out += d));
    child.on("close", (code) => {
      const errors = (out.match(/error TS\d+/g) ?? []).length;
      resolve({ code, errors, out: out.trim() });
    });
  });
}

// ---------------------------------------------------------------- fixtures

const FIXTURES = {
  library: {
    "package.json": JSON.stringify(
      {
        name: "fixture-lib",
        type: "module",
        exports: { ".": { types: "./dist/index.d.ts", import: "./dist/index.js" } },
        files: ["dist"],
        devDependencies: { typescript: "7.0.2" },
      },
      null, 2,
    ),
    "tsconfig.json": JSON.stringify(
      {
        compilerOptions: {
          target: "esnext",
          module: "nodenext",
          moduleResolution: "nodenext",
          strict: true,
          noUncheckedIndexedAccess: true,
          verbatimModuleSyntax: true,
          declaration: true,
          declarationMap: true,
          outDir: "dist",
          rootDir: "./src",
          isolatedDeclarations: true,
          types: [],
        },
        include: ["src"],
      },
      null, 2,
    ),
    "src/index.ts": "export function greet(name: string): string {\n  return `hi ${name}`;\n}\n",
  },
  cli: {
    "package.json": JSON.stringify(
      { name: "fixture-cli", type: "module", bin: { fixture: "./dist/main.js" } },
      null, 2,
    ),
    "tsconfig.json": JSON.stringify(
      {
        compilerOptions: {
          target: "esnext",
          module: "nodenext",
          moduleResolution: "nodenext",
          strict: true,
          erasableSyntaxOnly: true,
          noEmit: true,
          types: ["node"],
        },
        include: ["src"],
      },
      null, 2,
    ),
    "src/main.ts": "export function run(argv: readonly string[]): number {\n  return argv.length;\n}\n",
  },
};

async function runFixtures(bin) {
  const root = path.join(WORK, "fixtures");
  await fs.rm(root, { recursive: true, force: true });

  for (const [name, files] of Object.entries(FIXTURES)) {
    const dir = path.join(root, name);
    for (const [rel, content] of Object.entries(files)) {
      const target = path.join(dir, rel);
      await fs.mkdir(path.dirname(target), { recursive: true });
      await fs.writeFile(target, `${content}\n`);
    }
    const res = spawnSync(bin, ["--showConfig", "--project", path.join(dir, "tsconfig.json")], {
      encoding: "utf8",
    });
    if (res.status !== 0) {
      console.log(`✗ fixture ${name}: --showConfig failed\n${res.stdout}${res.stderr}`);
      process.exitCode = 1;
      continue;
    }
    const conf = JSON.parse(res.stdout).compilerOptions;
    const keys = ["strict", "module", "moduleResolution", "declaration", "isolatedDeclarations",
      "erasableSyntaxOnly", "noUncheckedIndexedAccess", "verbatimModuleSyntax"];
    const shown = keys.filter((k) => conf[k] !== undefined).map((k) => `${k}=${conf[k]}`);
    console.log(`✓ fixture ${name}`.padEnd(24) + shown.join(" "));
  }
}

// ---------------------------------------------------------------- main

async function main() {
  if (flag("--reinstall")) await fs.rm(CACHE, { recursive: true, force: true });

  const compilers = [];
  for (const v of VERSIONS) {
    compilers.push({ ...v, bin: await ensureCompiler(v.spec, { reinstall: false }) });
  }

  if (flag("--fixtures")) {
    await runFixtures(compilers[compilers.length - 1].bin);
    return;
  }

  const only = value("--file");
  const files = (await fs.readdir(REF_DIR))
    .filter((f) => f.endsWith(".md") && !f.startsWith("_"))
    .filter((f) => !only || f === only)
    .sort();

  await fs.mkdir(WORK, { recursive: true });

  const rows = [];
  let failures = 0;

  for (const file of files) {
    const markdown = await fs.readFile(path.join(REF_DIR, file), "utf8");
    const blocks = parseFences(markdown).filter((b) => b.meta && b.meta.kind !== "ignore");

    if (blocks.length === 0) {
      console.log(`· ${file}: no checkable fences`);
      continue;
    }

    for (const [index, block] of blocks.entries()) {
      const slug = `${file.replace(/\.md$/, "")}-${index}`;
      const ext = block.meta.lang;
      const snippet = block.body.join("\n");
      const row = { file, index, kind: block.meta.kind, results: {} };

      for (const compiler of compilers) {
        const version = Number(compiler.label);
        if (!meets(version, block.meta.min, block.meta.max)) {
          row.results[compiler.label] = "skipped";
          continue;
        }
        const dir = path.join(WORK, compiler.label);
        await fs.mkdir(dir, { recursive: true });
        const target = path.join(dir, `${slug}.${ext}`);
        await fs.writeFile(target, `${snippet}\n`);

        const { errors, out } = await compile(compiler.bin, target);
        const ok =
          block.meta.kind === "right" || block.meta.kind === "anti" ? errors === 0 : errors > 0;

        row.results[compiler.label] = ok ? "pass" : "FAIL";
        if (!ok) {
          failures += 1;
          row.detail = row.detail ?? {};
          row.detail[compiler.label] =
            errors === 0
              ? `expected a compile error, got none (${block.meta.kind})`
              : `${errors} error(s):\n${out.split("\n").slice(0, 6).join("\n")}`;
        }
      }
      rows.push(row);
      console.log(
        `${["pass", "skipped"].includes(row.results[compilers[0].label]) ? "·" : "✗"} ` +
          `${file}:${block.line} ${block.meta.kind}`.padEnd(46) +
          compilers.map((c) => `${c.label}=${row.results[c.label]}`).join(" "),
      );
    }
  }

  const total = rows.length;
  const checked = rows.reduce(
    (n, r) => n + Object.values(r.results).filter((v) => v !== "skipped").length,
    0,
  );

  console.log(`\n${total} checked fences, ${checked} compilations, ${failures} failure(s)`);

  if (failures > 0) {
    for (const row of rows.filter((r) => r.detail)) {
      console.log(`\n——— ${row.file} fence #${row.index} (${row.kind})`);
      for (const [version, detail] of Object.entries(row.detail)) {
        console.log(`  TS ${version}: ${detail}`);
      }
    }
    process.exitCode = 1;
  }
}

main().catch((err) => {
  console.error(err.stack ?? String(err));
  process.exitCode = 1;
});

#!/usr/bin/env node
// check-snippets.mjs — run every code example in references/ on the local Node.
//
//   js right    → exits 0
//   js wrong    → exits non-zero (Node rejects it)
//   js anti     → exits 0 (the banned pattern runs fine: nothing stops you)
//   ts right    → exits 0 under native type stripping
//   ts wrong    → exits non-zero (ERR_UNSUPPORTED_TYPESCRIPT_SYNTAX et al.)
//   cjs right   → exits 0 as a .cjs file
//   js ignore   → not executed
//
// Optional gates on the running Node major: ```js right min=22``` ```js wrong max=24```
//
// Usage: node check-snippets.mjs [--file typescript.md] [--verbose]
//
// Nothing is written outside the OS temp directory; no network is used.

import { spawn } from "node:child_process";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SKILL_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REF_DIR = path.join(SKILL_DIR, "references");
const WORK = path.join(os.tmpdir(), "pragmatic-nodejs", "snippets");
const NODE_MAJOR = Number(process.versions.node.split(".")[0]);

const args = process.argv.slice(2);
const verbose = args.includes("--verbose");
const onlyFile = args.includes("--file") ? args[args.indexOf("--file") + 1] : undefined;

function parseInfo(info) {
  const tokens = info.trim().split(/\s+/);
  const lang = tokens[0];
  if (!["js", "cjs", "ts", "mjs"].includes(lang)) return null;
  const kind = tokens.find((t) => ["right", "wrong", "anti", "ignore"].includes(t));
  const min = /^min=(\d+)$/.exec(tokens.find((t) => t.startsWith("min=")) ?? "");
  const max = /^max=(\d+)$/.exec(tokens.find((t) => t.startsWith("max=")) ?? "");
  return {
    lang: lang === "mjs" ? "js" : lang,
    kind: kind ?? "ignore",
    min: min ? Number(min[1]) : undefined,
    max: max ? Number(max[1]) : undefined,
  };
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

const extFor = (lang) => (lang === "cjs" ? "cjs" : lang === "ts" ? "ts" : "mjs");

function run(file) {
  return new Promise((resolve) => {
    const child = spawn(process.execPath, ["--no-warnings", file], {
      cwd: path.dirname(file),
      stdio: ["ignore", "pipe", "pipe"],
      env: { PATH: process.env.PATH ?? "", HOME: os.tmpdir(), TMPDIR: os.tmpdir(), NO_COLOR: "1" },
    });
    let out = "";
    let err = "";
    const timer = setTimeout(() => child.kill("SIGKILL"), 15_000);
    child.stdout.on("data", (d) => (out += d));
    child.stderr.on("data", (d) => (err += d));
    child.on("close", (code) => {
      clearTimeout(timer);
      resolve({ code: code ?? 1, out: out.trim(), err: err.trim() });
    });
  });
}

async function main() {
  await fs.rm(WORK, { recursive: true, force: true });
  await fs.mkdir(WORK, { recursive: true });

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
      console.log(`· ${file}: no executable fences`);
      continue;
    }

    const dir = path.join(WORK, file.replace(/\.md$/, ""));
    await fs.mkdir(dir, { recursive: true });
    await fs.writeFile(path.join(dir, "package.json"), `{ "type": "module" }\n`);

    for (const [index, block] of blocks.entries()) {
      const { kind, lang, min, max } = block.meta;
      if (min !== undefined && NODE_MAJOR < min) {
        console.log(`· ${file}:${block.line} ${lang} ${kind} — skipped (needs node >= ${min})`);
        continue;
      }
      if (max !== undefined && NODE_MAJOR > max) {
        console.log(`· ${file}:${block.line} ${lang} ${kind} — skipped (needs node <= ${max})`);
        continue;
      }

      const target = path.join(dir, `snip-${index}.${extFor(lang)}`);
      await fs.writeFile(target, `${block.body.join("\n")}\n`);
      const result = await run(target);
      checked += 1;

      const wantSuccess = kind === "right" || kind === "anti";
      const ok = wantSuccess ? result.code === 0 : result.code !== 0;

      console.log(
        `${ok ? "✓" : "✗"} ${file}:${block.line} ${lang} ${kind}`.padEnd(58) +
          `exit=${result.code}`,
      );

      if (!ok) {
        failures += 1;
        console.log(`   expected ${wantSuccess ? "success" : "failure"}`);
        const detail = (result.err || result.out).split("\n").slice(0, 6).join("\n   ");
        console.log(`   ${detail}`);
        if (verbose) console.log(`   file: ${target}`);
      }
    }
  }

  console.log(`\nnode ${process.versions.node}: ${checked} snippets run, ${failures} failure(s)`);
  if (failures > 0) {
    process.exitCode = 1;
  } else {
    await fs.rm(WORK, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error(err.stack ?? String(err));
  process.exitCode = 1;
});

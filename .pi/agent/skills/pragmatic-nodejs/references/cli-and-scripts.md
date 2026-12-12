# cli-and-scripts — small programs that behave

A CLI is a program other programs call. Its contract is: exit codes, streams, and arguments. Get those
right and it can be tested, piped, and scripted; get them wrong and every wrapper around it grows
special cases.

## Arguments: `node:util` `parseArgs`

```js right
import { parseArgs } from "node:util";

const { values, positionals } = parseArgs({
  args: ["--out", "dist", "src/a.js", "src/b.js"],
  options: {
    out: { type: "string", short: "o" },
    verbose: { type: "boolean", default: false },
    help: { type: "boolean", short: "h" },
  },
  allowPositionals: true,
});

console.log(values.out, values.verbose, positionals.length);
```

`parseArgs` is stable, needs no dependency, and rejects unknown flags. Hand-rolled `process.argv`
parsing is where `--out=dist` vs `--out dist` bugs come from.

Unknown flags should be a **usage error**, printed to stderr, with exit code 2 — not silently ignored:

```js right
import { parseArgs } from "node:util";

function parse(argv) {
  try {
    return { ok: true, values: parseArgs({ args: argv, options: {}, strict: true }).values };
  } catch (err) {
    process.stderr.write(`usage error: ${err.message}\n`);
    return { ok: false, code: 2 }; // caller decides; a CLI would set process.exitCode = 2
  }
}

console.log(parse(["--nope"]).code);
```

## Streams: data on stdout, everything else on stderr

| Output | Stream | Why |
|---|---|---|
| the actual result | `stdout` | `mytool > file.json` must work |
| progress, warnings, errors, logs | `stderr` | otherwise they corrupt the pipe |
| prompts / TTY UI | `stderr`, and check `process.stdout.isTTY` | same reason |

```js anti
// progress goes to stdout: `mytool > out.json` produces invalid JSON
process.stdout.write("processing...\n");
process.stdout.write('{"ok":true}\n');
```

```js right
process.stderr.write("processing...\n"); // humans see it
process.stdout.write('{"ok":true}\n');    // pipes get only the payload
```

Colour is a TTY concern: check `process.stdout.isTTY` (and honour `NO_COLOR` / `FORCE_COLOR`) instead of
emitting escape codes unconditionally.

## Exit codes and signals

```js right
function main(args) {
  if (args.includes("--fail")) {
    process.stderr.write("error: something went wrong\n");
    return 1; // the caller sets process.exitCode; pending writes still flush
  }
  return 0;
}

process.exitCode = main([]);
console.log("exit code:", process.exitCode);
```

`process.exitCode = 1` beats `process.exit(1)`: pending stdout writes are flushed, `finally` blocks
run, and `atexit`-style cleanup works. Exit codes worth honouring: `0` ok, `1` failure, `2` usage,
`130` SIGINT (the shell computes it — you rarely set it).

## Scripts in `package.json`

```json
{
  "scripts": {
    "start": "node --env-file-if-exists=.env src/main.js",
    "dev": "node --watch --watch-path=src src/main.js",
    "test": "node --test",
    "lint": "biome check",
    "check": "tsc --noEmit && biome check && node --test"
  }
}
```

- `--watch` is stable and replaces nodemon for the common case; `--watch-path` narrows it and avoids
  restart storms from generated files. [2]
- `node --run <script>` runs a package script without npm's overhead (useful in containers).
- Never put secrets in scripts; `--env-file` reads them from disk.

## Reading stdin without hanging

```js right
const chunks = [];
for await (const chunk of process.stdin) chunks.push(chunk);
console.log("bytes:", chunks.reduce((n, c) => n + c.length, 0));
```

The `for await` loop ends at EOF; `process.stdin.read()` returns `null` before data arrives and is the
usual source of "works interactively, empty when piped".

## One process, one job

A script should do one thing and exit. Long-lived state, retries and schedules belong in a service.
If a script grows a `--watch`-plus-daemon mode, it is no longer a script.

## Escape clause

- Throwaway debug scripts may ignore all of this; they live in `scratch/` and are not committed.
- A CLI that legitimately prints prose to stdout (a `--help` page) is fine — `--help` output is not
  usually piped into a parser.
- Interactive prompts may use a TUI library; then follow its stream conventions.

## Version note

`util.parseArgs`: added 18.3, stable 20. `--watch`/`--watch-path`: stable in current LTS lines.
`node --run`: Node 22. `process.exitCode`: forever. [1][2]

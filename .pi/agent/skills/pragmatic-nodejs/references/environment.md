# environment — which Node is this, and what does it have?

Node ships a major every six months, promotes minors to stable without a major bump, and drops lines on
a published schedule. Two thirds of "it works on my machine" is a version difference. Detect first.

## Detect

```bash
node -v                                   # v26.15.0
node -p "process.release.lts"             # "Lithium" | false
node -p "process.versions.v8"
cat .nvmrc 2>/dev/null; node -p "require('./package.json').engines?.node" 2>/dev/null
ls -1 | grep -E "^(package-lock|pnpm-lock|yarn.lock|bun.lockb)"             # which PM
node -p "require('./package.json').type ?? 'commonjs'"
```

## Lines and support (Dec 2026) [1]

| Line | Status | Notes |
|---|---|---|
| 27.x | alpha | do not target |
| **26.x "Lithium"** | **Active LTS** | the default choice for new work |
| 24.x "Krypton" | Maintenance LTS | fine, plan the upgrade |
| 22.x "Jod" | Maintenance LTS | the minimum most packages still claim |
| 20.x "Iron" | **EOL March 2026** | upgrade; no security patches |

`engines` is a claim, not enforcement (unless the package manager enforces it). Pin the runtime in
`.nvmrc`/`.node-version`, in the Docker image, and in CI — three places, one version.

## Feature availability — the table that decides "can I use this?"

| Feature | Stable since | Consequence |
|---|---|---|
| type stripping (`.ts` runs directly) | 24.12 / 25.2 (default since 22.18 / 23.6) | no build step needed, **erasable syntax only** [2] |
| `--experimental-transform-types` | **removed in 26.0.0** | enums/namespaces/param properties cannot run natively [2] |
| `node:test` | 20.0.0 | tests need no dependency [2] |
| permission model | 22.13 / 23.5 | `--permission` is production-ready [2] |
| `--env-file`, `--env-file-if-exists` | 20.6+ | `dotenv` is unnecessary [2] |
| `--watch`, `--watch-path` | 20.x | nodemon is unnecessary for simple cases [2] |
| `fetch`, `AbortSignal.timeout`, `structuredClone` | 18+ / 17.3 | no `node-fetch`, no manual cloning |
| `import.meta.dirname` / `filename` / `main` | 20.11+ / recent | no `fileURLToPath` dance [2] |
| `require(esm)` (sync modules) | current LTS lines | dual-package consumers hurt less [2] |
| `node:sqlite` | **1.2 release candidate** (25.7) | usable, still not stable — pin and watch [2] |

Anything you cannot find in this table: check the API page's stability banner before shipping it. [2]

## EOL is a security decision

An EOL line gets no security patches. That is not a style preference; it is CWE-1104 (use of unmaintained
components) waiting to happen. When you find one in production, report it with the date:

> Node 20 reaches EOL in March 2026; this service has no upgrade path and 14 dependencies pin `>=20 <21`.

Then ask before changing anything.

## Danger signals to report rather than fix

- `engines: ">=14"` while the code uses `??`, `?.`, `Array.at`, or `structuredClone`.
- No `.nvmrc`, no `engines`, no `packageManager` — three developers, three runtimes.
- A Dockerfile on `node:latest` (a moving target across majors) instead of `node:26-slim`.
- `--experimental-*` flags in a production `CMD`.
- `npm install` in CI (lockfile drift) or no lockfile committed.
- `process.version` checks scattered through the code instead of in one startup assertion.
- Two lockfiles (`package-lock.json` + `pnpm-lock.yaml`) — the last install wins, silently.

## Assert what you need, once

```js right
const MIN_MAJOR = 22;
const [major] = process.versions.node.split(".").map(Number);
if (major < MIN_MAJOR) {
  console.error(`requires Node >= ${MIN_MAJOR}, found ${process.versions.node}`);
  process.exitCode = 1;
}
console.log("node ok:", major >= MIN_MAJOR);
```

This is the one place a version check belongs. Scattering `if (process.version.startsWith("v22"))`
through the code is how a codebase becomes untestable on a new runtime.

## Container and deployment notes

| Setting | Why |
|---|---|
| `node:26-slim` (or the exact minor) | `latest` moves majors under you |
| `NODE_ENV=production` | some libraries change behaviour on it |
| `--max-old-space-size` | set it explicitly if the container limit is small; the default heap can exceed the cgroup |
| `CMD ["node", "src/main.js"]` (exec form) | shell form swallows signals, so graceful shutdown never runs |
| non-root `USER` | the process does not need root to bind a high port |

## Escape clause

- A library must support the oldest LTS your consumers plausibly run; that is often older than your app.
- A throwaway script may target whatever is installed.
- Serverless platforms pin the runtime for you; record which one in the README instead of guessing.

## Version note

LTS names and dates from the release index; the feature column is per API page. Both change — re-read
them when a new major lands rather than trusting this table for more than one cycle. [1][2]

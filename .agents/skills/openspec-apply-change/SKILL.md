---
name: openspec-apply-change
description: Implement tasks from an OpenSpec change, capture Obscura screenshot evidence for UI changes, then have the person approve the working diff in Plannotator before archiving. Use when the user wants to start implementing, continue implementation, or work through tasks. Also use when the user says "openspec apply", "opsx apply", or "openspec implement".
allowed-tools: Bash(openspec:*), Bash(plannotator:*), Bash(wt:*), Bash(obscura:*), Bash(node:*), Bash(npx:*), Bash(npm:*), subagent
license: MIT
compatibility: Requires openspec CLI.
metadata:
  author: openspec
  version: "1.0"
---

Implement tasks from an OpenSpec change.

**Store selection:** If the user names a store (a store is a standalone OpenSpec repo registered on this machine) or the work lives in one, run `openspec store list --json` to discover registered store ids, then pass `--store <id>` on the commands that read or write specs and changes (`new change`, `status`, `instructions`, `lifecycle actions`, `list`, `show`, `validate`, `archive`, `doctor`, `context`, `schemas`, `view`). Once selected, treat `--store <id>` as sticky for the rest of the workflow. Every unscoped example of those commands below is shorthand: before running it, append the flag. For example, run `openspec status --change "<name>" --json --store "<id>"`, not the unscoped form shown below. Other commands do not take the flag. Hints printed by commands already carry the flag; keep it on follow-ups. Without a store, commands act on the nearest local `openspec/` root.

**Project check:** These steps expect a project that already uses OpenSpec. Before the first step that writes anything (`new change`, `archive`, `sync specs`, or authoring an artifact file), confirm the project has a root: run `openspec list --json` (with `--store <id>` when a store is selected, since the store is then the root) and read `root`. A root object means the project is set up. `"root": null` means it is not - there is no `openspec/` directory here, and a write such as `openspec new change` would create one as a side effect. The command also exits non-zero, which is that answer rather than a broken CLI, so read the JSON instead of retrying or working around it.

One `"root": null` is not about setup: when a `status` error message starts with `Declared in` or `Invalid store declaration in` and names this project's `openspec/config.yaml` (or `config.yml`), the project does use OpenSpec through a store it declares, which this machine cannot resolve (the store is not registered, or the `store:` line is malformed). Do not treat it as uninitialized and skip the branches below: stop before writing and show the user that error's `message` and `fix`.

Otherwise, with no root, what happens next depends on how this workflow was reached:

- **Auto-selected**: you chose this workflow yourself, without the user naming OpenSpec, naming this skill, or invoking this skill by name. Stop using OpenSpec and answer the request normally, as you would with no OpenSpec installed. Do not ask them to set anything up and do not mention OpenSpec setup.
- **Explicit OpenSpec request**: the user named OpenSpec, named this skill, or invoked this skill by name. Stop before writing and ask how to proceed: set this project up (`openspec init`), target a store they already have (`--store <id>`), or continue without OpenSpec for this request. Wait for their answer.

In both branches, never create the root as a side effect: do not run `openspec init` until the user asks for it, do not hand-create `openspec/` files, and do not let a command create it.

**Input**: Optionally specify a change name (e.g., `openspec-apply-change add-auth`). If omitted, check if it can be inferred from conversation context. If vague or ambiguous you MUST prompt for available changes.

**Steps**

1. **Select the change**

   If a name is provided, use it. Otherwise:
   - Infer from conversation context if the user mentioned a change
   - Auto-select if only one active change exists
   - If ambiguous, run `openspec list --json` to get available changes and ask the user to select one

   Always announce: "Using change: <name>" and how to override (e.g., `openspec-apply-change <other>`).

   **Run where the change lives.** A change made in a worktree exists only in that checkout. If `openspec status --change "<name>"` reports it missing here, find the worktree that holds it with `wt list --format json` (each item's `worktree.path`) and use that path as the working directory: `cd "<path>" && openspec ...`. Ask before switching to or creating a worktree; this workflow never does that on its own.

2. **Check status to understand the schema**
   ```bash
   openspec status --change "<name>" --json
   ```
   Parse the JSON to understand:
   - `schemaName`: The workflow being used (e.g., "spec-driven")
   - `planningHome`, `changeRoot`, and `actionContext`: planning scope and edit constraints
   - Which artifact contains the tasks (typically "tasks" for spec-driven, check status for others)

3. **Get apply instructions**

   ```bash
   openspec instructions apply --change "<name>" --json
   ```

   This returns:
   - `contextFiles`: artifact ID -> array of concrete file paths (varies by schema - could be proposal/specs/design/tasks or spec/tests/implementation/docs)
   - Progress (total, complete, remaining)
   - Task list with status, source path, and source line
   - Dynamic instruction based on current state
   - Optional `context`: current required project instruction input from the selected root
   - Optional `operationGuidance`: current advisory guidance for apply
   - `missingArtifacts` (when present): required artifact ids with no output
   - Optional `lifecycle` (`before`, `completed`, `handling`) or `lifecycleError`: project lifecycle actions for this run. Older CLIs omit both. When both are absent, skip every lifecycle step below.

   **Handle states:**
   - If `state: "blocked"`: show the message and pause implementation. Skip lifecycle actions.
     - If `missingArtifacts` is non-empty: show the missing artifacts and the recovery step from the CLI’s `instruction` field. Keep the selected store on any follow-up command.
     - Otherwise, follow the CLI instruction to create or repair the schema-configured tracking file from existing planning artifacts. Do not assume another artifact is ready or start implementation while blocked.
   - If `state: "all_done"`: report that all tracked tasks are complete and suggest review or verification as appropriate before archiving. Skip `lifecycle.before`. If `lifecycle.completed` is present, read every `contextFiles` path first, then handle it following `lifecycle.handling`. If `lifecycleError` is present, report it and finish.
   - Otherwise: proceed to implementation

   Treat `context` as a required prompt-level input. Read and consider it, and
   apply relevant project facts, conventions, and constraints while implementing.
   Treat `operationGuidance` as optional additive advice. Read and consider every
   entry, and follow entries that are applicable and compatible with the built-in
   workflow.

   Keep both fields separate from CLI-returned state, missing artifacts, tasks,
   progress, `contextFiles`, and the built-in `instruction`. They are not
   evidence of task completion, do not replace the built-in instruction, and do
   not permit bypassing a blocked state. If context conflicts with the built-in
   instruction, an explicit user choice, or a CLI-controlled value, report the
   conflict and preserve the controlling value. If guidance is inapplicable or
   conflicts with those controlling inputs, do not follow it and explain why.
   These are prompt-level behavior contracts, not enforceable checks.

4. **Read context files**

   Read every file path listed under `contextFiles` from the apply instructions output.
   The files depend on the schema being used:
   - **spec-driven**: proposal, specs, design, tasks
   - Other schemas: follow the contextFiles from CLI output

   Do not copy `context` or `operationGuidance` verbatim into implementation
   files or planning artifacts unless the user separately asks for that content.

   When ready to implement, once per start or resume and before any edits:
   - If `lifecycleError` is present: report its `issues` and `fix`, and stop before editing anything.
   - If `lifecycle.before` is present: handle it following `lifecycle.handling`.

5. **Show current progress**

   Display:
   - Schema being used
   - Progress: "N/M tasks complete"
   - Remaining tasks overview
   - Dynamic instruction from CLI

6. **Implement tasks (loop until done or blocked)**

   For each pending task:
   - Show which task is being worked on
   - Make the code changes required
   - Keep changes minimal and focused
   - Before editing, confirm the checkbox at the returned `sourcePath` and `line` still matches the task description; if it does not, rerun the apply instructions and use the refreshed location
   - Mark the task complete at its returned `sourcePath` and `line`: `- [ ]` → `- [x]`
   - Rerun the apply instructions and confirm that task is now done and progress changed
   - Continue to next task

   Ignore `lifecycle` and `lifecycleError` on these reruns. Lifecycle actions come only from the Step 3 read.

   **Pause if:**
   - Task is unclear → ask for clarification
   - Implementation reveals a design issue → suggest updating artifacts
   - A task needs work beyond what the spec and tasks describe, or you are tempted to drop, narrow, defer, or accept exceptions to specified behavior to make it fit → surface the added scope and ask; do not absorb it silently
   - Error or blocker encountered → report and wait for guidance
   - User interrupts

7. **Capture UI evidence with Obscura**

   Screenshot evidence is required only for UI tests: captures of a rendered surface driven in a
   browser. Backend, API, unit, integration, migration, docs and config work needs none, and never
   turns a non-UI test into a browser test just to produce an image.

   Run this step when the change alters a rendered surface or any browser-visible behaviour. Skip
   it, naming which case applies, when the change touches no rendered surface (backend, data, docs,
   config, types) or the project cannot run its UI locally.

   Evidence is permanent and lives in the repo beside the change's specs, so a later reader can
   check the claimed behaviour without re-running anything:

   - `<changeRoot>/evidence/ui/<slug>.mjs` - the driver: `playwright-core` over obscura CDP, sets up
     the mocked state and asserts it
   - `<changeRoot>/evidence/screenshots/<slug>/<state>.png` - one image per state that driver
     captures; a single feature usually yields several (`default`, `empty`, `error`, `expanded`,
     `mobile`, `before`, `after`)
   - `<changeRoot>/evidence/README.md` - one line per capture: its scenario and state, the task or
     spec requirement it proves, and how to rerun it

   `changeRoot` comes from `openspec status --change "<name>" --json`. Use that path; never assume
   `openspec/changes/<name>`.

   **Mock the backend.** Every response the scenario depends on is fulfilled by the driver with
   `page.route()` + `route.fulfill({ status, contentType, body })` from a fixture JSON committed
   beside the script. Never a live server, a real account, or an unmocked third-party call. The
   exception is the one call whose real server behaviour the change is itself about; say so in that
   capture's README line.

   **Fix the frame.** Set viewport, device scale, locale and reduced motion in
   `browser.newContext({ viewport, deviceScaleFactor, locale, reducedMotion: 'reduce' })`; never
   wait on a fixed sleep. Timezone emulation is a silent no-op in obscura - `timezoneId`,
   `page.emulateTimezone` and `Emulation.setTimezoneOverride` all leave the page on the host zone -
   so start the server as `TZ=UTC obscura --allow-private-network serve ...` instead.

   **Assert, then capture.** The driver exits non-zero on a wrong selector, text, count, or geometry:
   `locator.waitFor(...)` already throws when the element never appears, and `node:assert` covers the
   rest. `playwright-core` ships no `expect`, so hand-roll the comparison rather than pulling in
   `@playwright/test`. A screenshot on its own is not a pass. Each state the change claims gets its
   own assertion and its own image: before and after, empty and populated, loading and error,
   expanded and collapsed, each variant and each breakpoint or viewport the specs name. Do not fold
   two claimable states into one image.

   **Capture every state concurrently, through pi-subagent workers.** Never walk the states one
   after another and never open a browser, server, or connection per state. Start one
   `TZ=UTC obscura --allow-private-network serve --port 9222` and one app-shell server for the whole
   run, then fan the states out to `subagent` workers in one parallel workflow: the parent splits
   `STATES` into disjoint slices, each child runs the committed driver for its slice, asserts, and
   captures. Measured here with eight heavy states (350ms app boot each): 6.8s sequential against
   1.25s at 8 concurrent, and sixteen states finish in 1.7s. Contexts cost ~8ms, a screenshot ~37ms,
   and the pixels are byte-identical to a sequential run (verified by sha256 over every capture), so
   concurrency buys time for free. A run of an entire feature should be seconds, not minutes.

   Dispatch the workers:

   ```js
   subagent({ workflow: "parallel", args: { tasks: slices.map((states) => ({
     agent: "worker", context: "fresh",
     task: `Capture UI evidence for ${slug}, states ${states.join(',')}. cwd: <changeRoot>.
       Run: node evidence/ui/${slug}.mjs --states=${states.join(',')}
       Each state proves: <claim>. obscura serve is already running on :9222 and the app shell on
       :8080. Assert then capture. Report each state's result and the duration. Do not edit the
       driver or weaken an assertion to make a state pass; report the failure instead.`,
   })) } })
   ```

   - Wait for every child, aggregate their failures into one report, and verify each expected PNG
     exists on disk before calling the run done. A worker that failed leaves its states unverified -
     re-run only those states after the fix.
   - Give every child a disjoint slice (`--states=`): two workers writing one file lose a capture.
   - A worker never weakens an assertion, retargets a selector, or edits the driver to make a state
     pass. If the page is wrong, the capture is wrong: that is a finding for the parent.
   - One child per worker slice, launched in a single fanout call, not a loop of sequential children.

   Keep it fast:

   - Derive the worker count from the machine; never hardcode it. `os.availableParallelism()` times
     2, capped at the state count, with `EVIDENCE_CONCURRENCY` as an override.
     `os.availableParallelism()` honours cgroup and CPU-affinity limits where `os.cpus().length`
     reports the host's cores regardless. Measured with the same driver: 32 states on 24 cores ran 32
     concurrent in 2.6s, under a 4-core affinity it chose 8 workers and took 4.9s, under 2 cores it
     chose 4 and took 8.0s.
   - About 2x cores is the useful ceiling: 64 heavy states took 6.4s at 24 concurrent, 5.3s at 48 and
     4.9s at 96; 128 light states took 5.9s at 24 and 6.4s at 96. One far-overshoot run threw
     `Target.disposeBrowserContext` protocol errors, so the limit is not infinite.
   - One `connectOverCDP` per worker, never one per state: obscura refuses the 129th connection
     (verified), which is what `--max-connections` guards - a limit, not a throughput knob. The
     worker count and the states each worker walks stay well under it.
   - `--workers` on `obscura serve` is process isolation, not speed: 8 heavy states took 2.49s on one
     worker and 2.53s on four.
   - Never `waitUntil: 'networkidle'` or `waitForLoadState('networkidle')`: it costs a ~500ms floor
     per state and can capture a half-rendered page. Wait for the app's own ready marker instead
     (a `data-ready` attribute, a settled locator), or `'load'` when the page needs nothing more.
   - Collect every failure and exit once: a queue plus a `failures` array, so one bad state still
     leaves the other captures on disk and the run reports all of them together.

   Driver recipe, checked against obscura 0.2.9 and playwright-core 1.66.0:

   ```js
   import { chromium } from 'playwright-core';
   import assert from 'node:assert/strict';
   import { mkdir } from 'node:fs/promises';
   import os from 'node:os';

   // { state, viewport, dpr, mock: [status, body], check(page) } per claim
   const ALL_STATES = [/* ... */];
   const only = (process.argv.find((a) => a.startsWith('--states=')) ?? '').slice(9)
     .split(',').filter(Boolean);
   const STATES = only.length ? ALL_STATES.filter((s) => only.includes(s.state)) : ALL_STATES;
   const APP_URL = 'http://127.0.0.1:8080/index.html';
   const OUT = 'evidence/screenshots/<slug>';
   const WORKERS = Number(process.env.EVIDENCE_CONCURRENCY)
     || Math.min(STATES.length, Math.max(2, (os.availableParallelism?.() ?? os.cpus().length) * 2));

   const browser = await chromium.connectOverCDP('http://127.0.0.1:9222');
   await mkdir(OUT, { recursive: true });
   const failures = [];
   const queue = [...STATES];

   await Promise.all(Array.from({ length: WORKERS }, async () => {
     while (queue.length) {
       const spec = queue.shift();
       const context = await browser.newContext({
         viewport: spec.viewport, deviceScaleFactor: spec.dpr,
         locale: 'en-US', reducedMotion: 'reduce',
       });
       try {
         const page = await context.newPage();
         await page.route('**/api/**', (route) => route.fulfill({
           status: spec.mock[0], contentType: 'application/json', body: JSON.stringify(spec.mock[1]) }));
         await page.goto(APP_URL);
         await page.locator('body[data-ready="1"]').waitFor({ state: 'attached' });
         await spec.check(page);
         await page.screenshot({ path: `${OUT}/${spec.state}.png` });
       } catch (error) {
         failures.push(`${spec.state}: ${error.message}`);
       } finally {
         await context.close();
       }
     }
   }));

   if (failures.length) { console.error(failures.join('\n')); process.exit(1); }
   ```

   Verified behaviour and its edges:

   - Serve the app shell on loopback with the project's own dev or static server; `page.route`
     intercepts before the request leaves the page, so a dev server pointed at a dead backend is
     fine. Obscura itself runs as `TZ=UTC obscura --allow-private-network serve --port 9222`. A
     loopback fixture needs `--allow-private-network` on `serve` too, not just on `fetch`; a
     `file://` fixture needs `serve --allow-file-access`.
   - `connectOverCDP` + `browser.newContext` + `page.route` + `locator` + `page.screenshot` all work,
     and `deviceScaleFactor: 2` at 900x600 writes a 1800x1200 PNG. `page.emulateMedia` works too.
   - The runner's `use.connectOptions` does **not** work: it calls `browserType.connect`, which speaks
     Playwright's own protocol, and times out. `expect(...).toHaveScreenshot()` baselines therefore
     stay out of reach - compare committed PNGs yourself, and do not design evidence around them.
   - Timezone: only the obscura process decides it (`TZ=UTC`), because `timezoneId`,
     `page.emulateTimezone` and `Emulation.setTimezoneOverride` are all silent no-ops. A page-level
     `context.addInitScript()` shimming `Intl.DateTimeFormat.prototype.resolvedOptions` and
     `Date.prototype.getTimezoneOffset` does work when a state needs a non-UTC zone, but it is a JS
     spoof, not engine time.
   - `page.clock.*` fails outright (`TypeError: ... reading 'bind'`). Freeze time in
     `addInitScript` instead - override `Date`/`Date.now` - and inject `@sinonjs/fake-timers` the same
     way when timers have to advance.
   - Stills are the evidence. `page.screencast.start({ onFrame })` also works, with `stop()` on the
     screencast object rather than on what `start` returns, and `tracing.start({ screenshots: true })`
     emits frames too - but both are driven by page activity, so a static state yields no frames, and
     `snapshots: true` alone yields none at all. Keep screencast, tracing and `recordVideo` out of
     committed evidence for that reason.
   - Fall back to `puppeteer-core` only to introspect an obscura gap: raw CDP fails with the method
     name in the error. Both clients render identically, so a capture does not depend on the client.

   Check `command -v obscura` first. If it is missing, or the driver cannot run, report that and
   the affected evidence as missing rather than claiming the behaviour verified.

   Commit the evidence with the code. If no task in the plan covers it, still capture it and say
   so at completion instead of adding tasks mid-apply.

8. **On completion or pause, show status**

   Display:
   - Tasks completed this session
   - Overall progress: "N/M tasks complete"
   - If all done (the latest apply response has `state: "all_done"` on tracked schemas, or implementation finished without pausing on schemas without task tracking): continue to Step 9 before reporting completion or suggesting archive.
   - If paused: explain why and wait for guidance. Do not handle `lifecycle.completed`.

9. **Review the tests and the evidence with pi-subagent reviewers**

   Before the diff reaches the person, independent read-only reviewers check the work the session
   just did, through the pi-subagents review loop (`/review-loop`, `prompts/review-loop.md`) with
   review angles fixed per unit of work - **one reviewer per touched test suite** and **one reviewer
   per evidence state**. The parent stays the loop controller and final decision-maker; children
   never spawn subagents or manage the loop. Loop contract:

   - At most 3 review rounds. Each round counts when fresh-context reviewers inspect the current
     diff after a worker pass. Stop early when reviewers report no P0, no P1 worth doing now, and
     no approved P2.
   - Reviewers read the repository, the change's specs/design/tasks, and the diff directly from
     files and commands - never from conversation history - and never edit files. They filter on
     evidence, not severity: only concrete issues caused or made reachable by this diff, with source
     proof, a test/repro, or a contract contradiction. Each finding is labelled P0/P1/P2 and each
     reviewer ends with `Merge verdict: BLOCK`, `OK`, or `OK with notes`. P0 blocks; P1 is fixed in
     this loop; P2 is report-only.
   - A P0 that is a scope, product or architecture decision is not patched: pause and put it to the
     person per the Pause rules above. Never apply a reviewer suggestion that needs their answer.
   - Fetch the prompt (`prompts/review-loop.md` in the pi-subagents package) before the first round
     if its contract is not in context, and follow its stop and reporting rules; a slash command is
     not callable from a skill, so apply the contract here rather than typing `/review-loop`.

   they do not depend on each other, and a per-suite or per-state reviewer reads only its own slice,
   so parallelism costs nothing in depth. Launch every one of them in a single fanout call.

   A *test suite* is how the project itself groups tests: one test file per suite when the project
   keeps a file per suite, otherwise the suite name from the runner's config or naming pattern
   (`*.spec.ts`, `*_test.go`, `tests/<suite>/`). A suite touched by the diff gets a reviewer; an
   untouched suite does not. An *evidence state* is one state of one driver
   (`<changeRoot>/evidence/screenshots/<slug>/<state>.png` and its entry in the driver's `STATES` and
   the `README.md` line).

   ```js
   subagent({ workflow: "parallel", args: { tasks: [
     ...suites.map((suite) => ({ agent: "reviewer", context: "fresh", label: `Test integrity: ${suite}`,
       task: `<suite files>, <spec/design/tasks paths>, diff vs base, claim proven per test, gaming checks, file:line findings, each labelled P0/P1/P2, end with Merge verdict` })),
     ...states.map(({ slug, state }) => ({ agent: "reviewer", context: "fresh", label: `Evidence: ${slug}/${state}`,
       task: `<driver path>, <png path>, <README line>, <claim it proves from the spec>, assert-then-capture, mock check, read the image, each finding labelled P0/P1/P2, end with Merge verdict` })),
   ] } })
   ```

   **Test integrity (one child per test suite).** Point the reviewer at the change's specs, design
   and tasks, the diff (`git diff` against the base), and that suite's test files. It answers one
   question: do these tests prove the specified behaviour, or do they pass regardless of the code?
   Make it report per test: the requirement it maps to, the assertion that would fail if the
   production code were reverted or mutated, and any gaming it found - asserting a constant the test
   itself defines, mocking the unit under test, `expect(fn).toHaveBeenCalled()` standing in for an
   outcome, a swallowed error or bare `try/catch`, weakened or deleted assertions, skipped/todo/`.only`
   tests, snapshot or expected-value rewrites, a test shaped to the current bug, happy-path-only
   coverage of a spec's failure case. It cites file:line for every finding and says which tests
   genuinely hold.

   **Evidence (one child per evidence state).** Point the reviewer at that state's driver entry, its
   PNG, its `README.md` line, the spec claim it is meant to prove, and the driver's mock setup. It
   checks: the state's claim has its own capture and its own assertion; the README line names the
   claim and how to rerun it; the image actually shows the claimed state when read (a blank,
   half-rendered, error-page or wrong-breakpoint PNG is a failure, not a capture); every backend
   response this state depends on is fulfilled with `page.route()` and no live backend, account or
   third-party service is touched; the driver exits non-zero on failure and the run's exit code was
   checked; nothing is left in `/tmp` and this capture is not stale against the code. No evidence
   states, or Step 7 skipped: skip these children, naming that reason, only when the change touches
   no rendered surface.

   Run all reviewers in one fanout call. After they return, the parent synthesizes into P0 blockers
   or decisions needing the person, P1 fixes worth doing now, P2 report-only notes, and items to
   ignore or defer with a reason - then **every fixable reviewer result gets its own `worker`**, in
   one parallel call, in isolated worktrees:

   ```js
   subagent({ workflow: "parallel", args: { tasks: results.map((r) => ({
     agent: "worker", context: "fresh", worktree: true, label: `Address: ${r.label}`,
     task: `Reviewer result: <finding text, file:line>. cwd: <changeRoot>.
       Address this result and only this result: <the fix per the spec, or the verification + report
       for a clean result>. Re-run the suite or evidence state you touched and report its exit code
       and duration. Keep the change inside the specs and tasks; do not touch other results' files,
       do not weaken a test, and report anything that needs scope, spec or design change instead of
       implementing it.`,
   })) } })
   ```

   - One worker per fixable reviewer result - a clean result gets no writer, its round report on
     record is its answer. Never merge two P1 findings into one worker, and never fix a finding
     inline in the parent.
   - Every worker is an isolated writer: `worktree: true` (or a disjoint file set per child when the
     results touch different files and the harness stays out of the way) so two workers cannot
     overwrite each other. The parent integrates the returned worktrees/branches into the change
     checkout afterwards and resolves any overlap. No hard `toolBudget`/`usageBudget` on fix
     workers.
   - A worker gets only the synthesized P1 fixes for its result, fixes them against the spec, runs
     focused validation, and reports changed files, commands with exit codes, validation evidence,
     surprises, and anything left undone. If the spec's behaviour is not implemented, it implements
     it. Never weaken a test to fit the code. A gamed or vacuous test is a defect in this change.
   - After integration, re-run the project's checks and re-capture through Step 7 any evidence a
     worker invalidated, then open the next round: fresh reviewers, targeted to the named findings
     only when the fix was narrow (is the finding resolved, did the fix introduce a new concrete
     defect in its blast radius, do prior P1/P2 notes still stand), or the full per-suite/per-state
     fanout when the change was material. A stale capture is a finding that stays open.
   - The parent inspects the final diff, confirms focused validation, and records the loop outcome:
     rounds run, fixes applied, validation, deferred items, why it stopped.
   - If the `subagent` tool, the `reviewer` or the `worker` agent is unavailable, say so once and
     continue to Step 10; do not stall the change on it.

10. **Review the working diff with Plannotator**

   <!-- plannotator-code-gate: v2 -->
   Implementation is done, so put the diff in front of the person before you call the change complete.

   ```bash
   plannotator review --gate --json
   ```

   - This reviews the local VCS changes from the repository (git by default). It opens a browser and blocks
     until the person decides, which can take minutes. Give it a long timeout, or run it in the background
     and read stdout when it exits. Never kill it: a session ended early reads as no feedback. If a session
     is cut off by a time limit, run the same command again.
   - Check `command -v plannotator` first. If it is missing, or the command exits 2 (usage or startup
     error), say so once and skip the gate.
   - If there is nothing to review (no local changes), say so and skip the gate.
   - Classify the outcome only by the JSON `decision` field, never by `message` text:
     - `approved` → continue to Step 11. Notes on an approval are guidance, not a blocking change request:
       apply the ones that are in scope for this change, and report the rest.
     - `annotated` → treat the feedback as a change request. Fix the code, run the project's checks,
       re-capture the Step 7 evidence any fix invalidated and re-run the Step 9 reviewers on what
       changed, make sure the task checkboxes still match what is implemented, then review again. At most 3 rounds; after
       that, stop and report what is still open.
     - `dismissed` → stop. Do not report the change as reviewed, verified, or ready to archive, and do not
       archive it.

11. **Report completion**

   Only after Step 10 is `approved` (or the gate was skipped for a stated reason): if
   `lifecycle.completed` from Step 3 is present, handle it once following `lifecycle.handling`. If
   `lifecycleError` is present, report it and finish. Then produce the completion output below.

**Output During Implementation**

```
## Implementing: <change-name> (schema: <schema-name>)

Working on task 3/7: <task description>
[...implementation happening...]
✓ Task complete

Working on task 4/7: <task description>
[...implementation happening...]
✓ Task complete

Capturing UI evidence (Obscura): 8 states, 6 subagent workers
[...workers assert, then capture in parallel...]
✓ evidence/screenshots/<slug>/{default,empty,error,expanded,mobile,tablet,wide,narrow}.png in 1.3s

Reviewing tests and evidence (review-loop, max 3 rounds): <S> suite reviewers, <M> state reviewers (all parallel)
✓ round 1: P0 <n>, P1 <n>, P2 <n> -> <P1> fix workers in isolated worktrees
✓ integration + validation: <checks run, evidence re-captured>
✓ round 2: Merge verdict OK; stopped: <why>
```

**Output On Completion**

```
## Implementation Complete

**Change:** <change-name>
**Schema:** <schema-name>
**Progress:** 7/7 tasks complete ✓

### Completed This Session
- [x] Task 1
- [x] Task 2
...

All tracked tasks are complete.

**UI evidence:** <N drivers and M captures under `<changeRoot>/evidence/`, one line per state, or why none applies>

**Reviewers:** <test-integrity and evidence findings, what was fixed, or why a reviewer was skipped>

**Review:** <Plannotator decision, e.g. approved>
<reviewer notes you applied, one line each, or "nothing to address">

When you're ready, ask me to archive this change.
```

**Output On Pause (Issue Encountered)**

```
## Implementation Paused

**Change:** <change-name>
**Schema:** <schema-name>
**Progress:** 4/7 tasks complete

### Issue Encountered
<description of the issue>

**Options:**
1. <option 1>
2. <option 2>
3. Other approach

What would you like to do?
```

**Guardrails**
- Keep going through tasks until done or blocked
- Always read context files before starting (from the apply instructions output)
- If task is ambiguous, pause and ask before implementing
- If implementation reveals issues, pause and suggest artifact updates
- Keep code changes minimal and scoped to each task
- Update task checkbox immediately after completing each task
- Pause on errors, blockers, or unclear requirements - don't guess
- When a task needs work beyond what the spec describes, surface the added scope and pause - never silently narrow, defer, or simplify away specified behavior
- Only mark a task `- [x]` when its specified behavior is fully implemented, not when it is partially done or deferred
- Use contextFiles from CLI output, don't assume specific file names
- Use each task's sourcePath and line to update its exact checkbox
- Screenshot evidence is for UI tests only; never capture, or make a non-UI test a browser test, to have an image to show
- Never capture UI evidence against a live backend, a real account, or unmocked third-party responses
- Treat a screenshot with no assertion behind it as no evidence, and never report UI behaviour verified when its driver or capture is missing or when the driver's own exit code is unchecked
- Write evidence only under `<changeRoot>/evidence/`; leave nothing in `/tmp`, and re-capture any capture a fix invalidated rather than leaving a stale screenshot beside fresh code
- Never drop a claimable state down to a single shared image; every state the change claims keeps its own capture
- Capture every state concurrently through pi-subagent workers in a single run - one obscura server, one driver, disjoint state slices, one connection per worker - and report the run's duration; a UI evidence pass measured in minutes is a bug
- Never let an evidence worker or a reviewer edit the driver, weaken an assertion, or edit the code it is judging; findings come back to the parent to fix
- Never present the diff while a Step 9 reviewer finding is open or a capture it invalidated is stale; fix and re-review first
- Step 9 fans out one reviewer per touched test suite and one per evidence state, all in a single parallel call - never one reviewer for all suites or all states
- Step 9 is the pi-subagents review-loop contract (max 3 rounds, P0/P1/P2 labels, `Merge verdict`, stop when no P0/P1 and no approved P2); never exceed the round cap or keep looping for polish
- Every fixable Step 9 finding gets its own `worker` child launched in one parallel call - never fixed inline in the parent and never two findings per worker
- Step 9 workers edit in isolation (worktree or disjoint files) and the parent integrates their work; two workers never write one file at once
- Do not pull a full browser into the project for evidence: `playwright-core` is fine (no browser
  download), `playwright` or a Chromium install is not; obscura is the browser
- Do not use context or operation guidance as proof that a task is complete
- Apply relevant project context; report conflicts with controlling workflow inputs
- Consider every guidance entry; explain any inapplicable or conflicting advice
- Do not copy runtime context or operation guidance into implementation files or planning artifacts
- Preserve CLI-controlled blocked/ready/all-done behavior and completion criteria
- Take lifecycle actions only from the Step 3 read, never from `openspec lifecycle actions`
- Handle `lifecycle.before` once before edits and `lifecycle.completed` once when Apply finishes implementing (`state: "all_done"` on tracked schemas, or after finishing without pausing on schemas without task tracking), never when blocked or paused
- What an action does, including pausing for input, comes from its own `instructions`
- Never report a change as complete or ready to archive while the Plannotator review is unanswered or was `dismissed`
- A UI change is not verified until its Obscura driver passes and its capture is committed under `<changeRoot>/evidence/`
- A review that came back `annotated` is a change request against the code, not a new scope: fix it within what the specs and tasks describe, and surface anything that does not fit instead of absorbing it
- Approval of the diff never authorizes archiving. Archive only when the user asks, and only after the review is approved

**Fluid Workflow Integration**

This skill supports the "actions on a change" model:

- **Can be invoked anytime**: Before all artifacts are done (if tasks exist), after partial implementation, interleaved with other actions
- **Allows artifact updates**: If implementation reveals design issues, suggest updating artifacts - not phase-locked, work fluidly
